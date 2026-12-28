#!/usr/bin/env bash
# Guarda estatica da Etapa 10 (CI reprodutivel): nenhum pin pode voltar
# a flutuar (tag de action, stable/latest de SDK/runner/Docker) nem
# divergir entre workflows/Dockerfile, os nomes dos required checks do
# gate da Etapa 3 (deploy/github-ruleset-main.json) tem de continuar
# existindo como job de verdade, e o Deploy Tests tem de gatear a
# release pelo needs.
#
# Parser estrutural em python3 stdlib (sem PyYAML: nao e garantido no
# runner), nao grep solto. Furos que a versao por grep deixava passar
# e esta fecha:
#  1. setup sem versao num job (remover flutter-version/sdk/java-version
#     de um passo passava: a versao unica vinha dos outros jobs) — agora
#     cada passo setup-* tem de declarar a versao, no formato exato
#     (Flutter/Dart x.y.z, Java x.y.z.w+build, ex. Temurin 17.0.21.1+2 — sem o +build o setup-java normaliza p/ 17.0.21+1, que nao existe no Adoptium), e a
#     contagem de passos casa com a de versoes declaradas;
#  2. versao divergente com aspas duplas/sem aspas era ignorada pela
#     extracao so-entre-aspas-simples — agora todo valor e lido e
#     validado, com ou sem aspas;
#  3. runs-on fora do formato exato (lista [ubuntu-latest], expressao
#     de matrix, self-hosted, outro label) passava — agora todo
#     runs-on tem de ser um label da allowlist, e todo job tem runs-on
#     (ou uses de reusable workflow pinado por SHA);
#  4. Dockerfile com base sem tag (= latest), tag so-major (dart:3),
#     --platform=... antes da imagem ou FROM ${ARG} passava — agora
#     cada FROM tem de ser exatamente dart:<Dart do CI> ou
#     debian:trixie-slim; stage novo exige mudar esta guarda de
#     proposito;
#  5. pub get sem --enforce-lockfile partido em continuacao de linha,
#     pub upgrade/add (mexe no lockfile) e comentario fingindo o
#     comando passavam — agora comentarios sao removidos, continuacoes
#     sao juntadas e cada comando pub e conferido, no CI e no
#     Dockerfile;
#  6. persist-credentials contado no arquivo inteiro (comentario ou
#     passo alheio compensava um checkout sem a trava) — agora e
#     conferido passo a passo, e qualquer persist-credentials que nao
#     seja false falha;
#  7. required check / Deploy Tests existindo so em comentario, ou
#     job decorativo (if: false, continue-on-error: true) passava —
#     agora nome tem de ser o name: de um job parseado, sem if: false
#     nem continue-on-error: true em job/passo, e os 5 build-* mais o
#     create-release tem de ter deploy-tests no needs;
# 12. workflow novo em .github/workflows/ nao era escaneado, a mesma
#     action podia ter SHA diferente em cada arquivo, permissions:
#     write-all passava e ruleset ilegivel/vazio passava calado —
#     agora todos os workflows sao escaneados, action tem um SHA so,
#     write so onde ja existe (security-events do CodeQL, contents do
#     create-release) e ruleset sem required check e falha;
#  8. gatilho nao era conferido: paths-ignore em pull_request (ou
#     branches fora da main, ou pull_request_target) fazia o required
#     check nunca reportar em PR com a guarda verde — agora on: e
#     parseado e pull_request so aceita branches: [main];
#  9. job obrigatorio decorativo por expressao: if restritivo
#     (event_name == 'push'), continue-on-error: ${{ true }},
#     if: ${{false}} e strategy/matrix (renomeia o check para
#     "Nome (matrix)") passavam — agora job de required check (e o
#     Deploy Tests) nao tem if/continue-on-error/strategy/uses, nem
#     nos passos, e as variantes de false/true sao normalizadas;
# 10. YAML fora do formato parseado: chave com aspas duplicada
#     ('runs-on': ubuntu-latest depois do runs-on fixo), flow mapping
#     (permissions: {contents: write}, with: {...}), anchor/alias/
#     merge key e chave duplicada em job/passo/with passavam — agora
#     linha estrutural assim e falha (fail-closed);
# 13. mascaramento de falha dentro do passo de job required
#     (cmd || true, cmd; exit 0, set +e) passava: job sem if/
#     continue-on-error, mas o comando que reprovaria era engolido
#     e o check reportava verde — agora o run: de todo job de
#     required check e varrido e || true/:/exit 0, exit 0 solto e
#     set +e sao falha (fail-closed: nem em string/comentario de
#     codigo; comentario de linha inteira e removido antes);
# 14. Dependabot era conferido so por regex do ecosystem: directory
#     errado (docker em /, pub sem pubspec) passava e o bump nunca
#     vinha — agora as entradas sao parseadas e o conjunto
#     (ecosystem, directory) tem de ser o exato, com o manifesto
#     presente no diretorio; e o Deploy Tests tem de instalar o
#     lint de shell e buildar/smokar o Docker do servidor (sem
#     isso o lint pula em silencio e a imagem so quebra no deploy),
#     com o restante do escopo do plano deferido por escrito no
#     cabecalho do ci.yml (a guarda confere que nao some).
# 11. inputs de action nao eram conferidos: setup-java sem
#     verify-signature/force-download (ou com false/check-latest),
#     checkout com repository/ref/token de outro repo e
#     flutter-action com flutter-version-file/git-source passavam —
#     agora cada action conhecida tem allowlist de inputs, action
#     nova exige mudar esta guarda, e setup-java exige
#     verify-signature: true + force-download: true.
#
# Residual (declarado no cabecalho do ci.yml e do server/Dockerfile;
# esta guarda confere que a declaracao nao some): label de runner nao
# congela a imagem, apt sem pin de versao, tag Docker sem digest,
# cache restaurado nao verificado e Gradle wrapper sem checksum.
#
# Uso: bash deploy/tests/test-etapa10-ci-reprodutivel.sh
set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

python3 - "$REPO_ROOT" <<'PYEOF'
import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
results = []


def ok(msg):
    results.append((True, msg))


def fail(msg):
    results.append((False, msg))


def check(cond, msg_ok, msg_fail):
    ok(msg_ok) if cond else fail(msg_fail)


quiet_ok = 0


def check_quiet(cond, msg_fail):
    """Conferencia por item: so falha aparece (log do CI legivel)."""
    global quiet_ok
    if cond:
        quiet_ok += 1
    else:
        fail(msg_fail)


def strip_comment(line):
    """Remove comentario YAML fora de aspas (# precedido de espaco)."""
    in_s = in_d = False
    for i, ch in enumerate(line):
        if ch == "'" and not in_d:
            in_s = not in_s
        elif ch == '"' and not in_s:
            in_d = not in_d
        elif ch == "#" and not in_s and not in_d and (i == 0 or line[i - 1] in " \t"):
            return line[:i]
    return line


def unquote(value):
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
        return value[1:-1]
    return value


def norm_expr(value):
    """Normaliza if/continue-on-error: ${{false}}, 'false', !true..."""
    v = unquote(value or "").strip().lower()
    if v.startswith("${{") and v.endswith("}}"):
        v = v[3:-2]
    return re.sub(r"\s+", "", unquote(v.strip()))


def parse_workflow(path):
    """Jobs/passos dos workflows deste repo (indentacao 2/4/6/8/10).

    Estrutura fora desse formato nao e ignorada em silencio: as
    conferencias globais por regex (uses/runs-on/versoes) rodam sobre
    todas as linhas sem comentario, parseadas ou nao.
    """
    raw = path.read_text(encoding="utf-8")
    lines = [strip_comment(l).rstrip() for l in raw.splitlines()]
    wf = {"path": path, "raw": raw, "lines": lines, "top": {},
          "top_keys": [], "structural": [],
          "top_permissions": {}, "jobs": {}}
    in_jobs = False
    job = step = None
    in_with = in_needs = in_top_perm = in_job_perm = False
    run_indent = None
    for line in lines:
        if not line.strip():
            continue
        if "\t" in line[:len(line) - len(line.lstrip())]:
            fail(f"{path.name}: tab na indentacao: {line.strip()!r}")
            continue
        indent = len(line) - len(line.lstrip(" "))
        text = line.strip()
        if run_indent is not None:
            if indent > run_indent:
                step["run"] += text + "\n"
                continue
            run_indent = None
        wf["structural"].append(line)
        if indent == 0:
            key, _, value = text.partition(":")
            wf["top"][key.strip()] = value.strip()
            wf["top_keys"].append(key.strip())
            in_jobs = key.strip() == "jobs"
            in_top_perm = key.strip() == "permissions"
            job = step = None
            in_with = in_needs = in_job_perm = False
            continue
        if in_top_perm and indent == 2 and ":" in text:
            k, _, v = text.partition(":")
            wf["top_permissions"][k.strip()] = unquote(v)
            continue
        if not in_jobs:
            continue
        if indent == 2 and re.fullmatch(r"[\w-]+:", text):
            job = {"name": None, "runs-on": None, "needs": [], "if": None,
                   "continue-on-error": None, "uses": None, "keys": [],
                   "permissions": {}, "steps": []}
            wf["jobs"][text[:-1]] = job
            step = None
            in_with = in_needs = in_job_perm = False
            continue
        if job is None:
            continue
        if in_needs and indent == 6 and text.startswith("- "):
            job["needs"].append(unquote(text[2:]))
            continue
        if indent == 6 and text.startswith("- "):
            step = {"uses": None, "run": "", "if": None, "keys": [],
                    "continue-on-error": None, "with": {},
                    "with_keys": []}
            job["steps"].append(step)
            in_with = in_needs = in_job_perm = False
            text = text[2:].strip()
            if not text:
                continue
            indent = 8  # primeiro campo do passo, na linha do "- "
        if indent == 4 and ":" in text:
            k, _, v = text.partition(":")
            k, v = k.strip(), v.strip()
            job["keys"].append(k)
            in_with = in_job_perm = False
            in_needs = k == "needs" and not v
            if k == "needs" and v:
                job["needs"] = [unquote(x) for x in
                                v.strip("[]").split(",") if x.strip()]
            elif k == "permissions":
                in_job_perm = True
            elif k in ("name", "runs-on", "if", "continue-on-error",
                       "uses"):
                job[k] = unquote(v)
            step = None
            continue
        if in_job_perm and indent == 6 and ":" in text:
            k, _, v = text.partition(":")
            job["permissions"][k.strip()] = unquote(v)
            continue
        if step is not None and indent == 8 and ":" in text:
            k, _, v = text.partition(":")
            k, v = k.strip(), v.strip()
            step["keys"].append(k)
            in_with = k == "with"
            if k == "run":
                if v in ("|", ">", "|-", ">-", "|+", ">+"):
                    run_indent = indent
                else:
                    step["run"] += v + "\n"
            elif k in ("uses", "if", "continue-on-error"):
                step[k] = unquote(v)
            continue
        if step is not None and in_with and indent == 10 and ":" in text:
            k, _, v = text.partition(":")
            step["with"][k.strip()] = unquote(v)
            step["with_keys"].append(k.strip())
            continue
    return wf


wf_dir = root / ".github" / "workflows"
wf_paths = sorted(wf_dir.glob("*.yml")) + sorted(wf_dir.glob("*.yaml"))
check({p.name for p in wf_paths} >= {"ci.yml", "codeql.yml"},
      "workflows ci.yml e codeql.yml presentes",
      f"workflows esperados ausentes: {[p.name for p in wf_paths]}")
workflows = [parse_workflow(p) for p in wf_paths]
ci = next((w for w in workflows if w["path"].name == "ci.yml"), None)

# --- Formato: nada que o parser nao enxerga (fail-closed) ----------
# Chave com aspas, flow mapping, anchor/alias/merge key e chave
# duplicada sao YAML valido que escaparia das conferencias abaixo
# (ex.: um segundo 'runs-on': ubuntu-latest, ou permissions em
# {contents: write}). Linha estrutural assim e falha; conteudo de
# bloco run: nao e estrutural e nao entra aqui.
for wf in workflows:
    name = wf["path"].name
    for line in wf["structural"]:
        check_quiet(
            not re.match(r"\s*-?\s*[\"'][^\"']+[\"']\s*:", line)
            and not re.match(r"\s*-?\s*[\w-]+:\s*\{", line)
            and not re.search(r"(^|\s)<<\s*:", line)
            and not re.search(r":\s*[&*][\w-]+(\s|$)", line),
            f"{name}: YAML fora do formato conferido "
            f"(aspas/flow/anchor/merge): {line.strip()!r}")
    check_quiet(len(wf["top_keys"]) == len(set(wf["top_keys"])),
                f"{name}: chave de topo duplicada: {wf['top_keys']}")
    for job_id, job in wf["jobs"].items():
        check_quiet(len(job["keys"]) == len(set(job["keys"])),
                    f"{name}:{job_id} chave de job duplicada: "
                    f"{job['keys']}")
        for step in job["steps"]:
            check_quiet(len(step["keys"]) == len(set(step["keys"]))
                        and len(step["with_keys"])
                        == len(set(step["with_keys"])),
                        f"{name}:{job_id} chave duplicada em passo/with: "
                        f"{step['keys']}/{step['with_keys']}")

# --- Gatilhos: required check tem de reportar em PR ----------------
def parse_triggers(wf):
    """on: -> {gatilho: {chave: valor ou [itens]}} (indentacao 2/4/6)."""
    triggers, current, key = {}, None, None
    in_on = False
    for line in wf["structural"]:
        indent = len(line) - len(line.lstrip(" "))
        text = line.strip()
        if indent == 0:
            in_on = text == "on:"
            current = key = None
            continue
        if not in_on:
            continue
        if indent == 2 and re.fullmatch(r"[\w-]+:", text):
            current = text[:-1]
            triggers[current] = {}
            key = None
        elif current and indent == 4 and ":" in text:
            k, _, v = text.partition(":")
            key = k.strip()
            triggers[current][key] = unquote(v) if v.strip() else []
        elif current and key and indent == 6 and text.startswith("- "):
            if isinstance(triggers[current][key], list):
                triggers[current][key].append(unquote(text[2:]))
    return triggers


for wf in workflows:
    name = wf["path"].name
    triggers = parse_triggers(wf)
    check(set(triggers) <= {"push", "pull_request", "workflow_dispatch",
                            "schedule"}
          and {"push", "pull_request"} <= set(triggers),
          f"{name} gatilhos push+pull_request (sem pull_request_target)",
          f"{name} gatilhos fora do previsto: {sorted(triggers)}")
    pr = triggers.get("pull_request", {})
    check(pr == {"branches": "[main]"} or pr == {"branches": ["main"]},
          f"{name} pull_request so branches [main], sem paths/types",
          f"{name} pull_request restritivo (required check nao "
          f"reportaria em PR): {pr}")
    push = triggers.get("push", {})
    push_paths = push.get("paths-ignore", [])
    if isinstance(push_paths, str):
        push_paths = [x.strip().strip("'\"")
                      for x in push_paths.strip("[]").split(",")
                      if x.strip()]
    check(set(push) <= {"branches", "paths-ignore"}
          and push.get("branches") in ("[main]", ["main"])
          and set(push_paths) <= {"docs/**", "**.md", "**/*.md"},
          f"{name} push so main (paths-ignore so docs)",
          f"{name} push fora do previsto: {push}")

# --- Actions: SHA unico por action, em todos os workflows ----------
action_shas = {}
uses_total = 0
for wf in workflows:
    for line in wf["lines"]:
        m = re.match(r"\s*-?\s*uses:\s*(\S+)", line)
        if not m:
            continue
        uses_total += 1
        ref = unquote(m.group(1))
        m2 = re.fullmatch(r"([\w.-]+/[\w.-]+(?:/[\w.-]+)?)@([0-9a-f]{40})", ref)
        if not m2:
            fail(f"{wf['path'].name}: uses sem pin de SHA de commit: {ref}")
        else:
            action_shas.setdefault(m2.group(1), set()).add(m2.group(2))
for action, shas in sorted(action_shas.items()):
    check(len(shas) == 1, f"{action} num SHA unico",
          f"{action} com SHAs divergentes: {sorted(shas)}")
check(uses_total > 0, f"{uses_total} uses conferidos",
      "nenhum uses encontrado (parser/arquivo quebrado?)")

# --- Runners: allowlist exata, todo job com runs-on ----------------
ALLOWED_RUNNERS = {"ubuntu-26.04", "windows-2025", "macos-15"}
for wf in workflows:
    for line in wf["lines"]:
        m = re.match(r"\s*runs-on:\s*(.*)$", line)
        if m:
            value = unquote(m.group(1))
            check_quiet(value in ALLOWED_RUNNERS,
                        f"{wf['path'].name}: runs-on fora da allowlist: "
                        f"{value!r}")
    for job_id, job in wf["jobs"].items():
        check_quiet(job["runs-on"] in ALLOWED_RUNNERS or job["uses"],
                    f"{wf['path'].name}:{job_id} sem runs-on fixo "
                    f"({job['runs-on']!r})")

# --- Versoes: formato exato, unicas, declaradas em cada setup ------
VERSION_FORMATS = {
    "flutter-version": r"\d+\.\d+\.\d+",
    "java-version": r"\d+\.\d+\.\d+\.\d+\+\d+",  # Temurin exato c/ build, ex. 17.0.21.1+2
}
declared = {k: [] for k in VERSION_FORMATS}
for wf in workflows:
    for line in wf["lines"]:
        m = re.match(r"\s*-?\s*(flutter-version|java-version):\s*(\S+)", line)
        if m:
            declared[m.group(1)].append(unquote(m.group(2)))
versions = {}
for key, fmt in VERSION_FORMATS.items():
    values = declared[key]
    check(bool(values) and all(re.fullmatch(fmt, v) for v in values)
          and len(set(values)) == 1,
          f"{key} exato e unico ({values[0] if values else '-'})",
          f"{key} ausente/impreciso/divergente: {sorted(set(values))}")
    versions[key] = values[0] if values else None

# Inputs permitidos por action: input novo (repository/ref no
# checkout, flutter-version-file, check-latest, cache-key...) muda a
# fonte/versao do que roda sem mudar o pin — exige mudar esta guarda.
ALLOWED_WITH = {
    "actions/checkout": {"persist-credentials"},
    "actions/cache": {"path", "key", "restore-keys"},
    "actions/upload-artifact": {"name", "path", "retention-days"},
    "actions/download-artifact": {"name", "path"},
    "actions/setup-java": {"distribution", "java-version",
                           "verify-signature", "force-download",
                           "cache", "cache-dependency-path"},
    "dart-lang/setup-dart": {"sdk"},
    "subosito/flutter-action": {"flutter-version", "channel", "cache"},
    "github/codeql-action/init": {"languages", "build-mode"},
    "github/codeql-action/analyze": {"category"},
    "softprops/action-gh-release": {"tag_name", "name", "draft",
                                    "prerelease",
                                    "generate_release_notes", "body",
                                    "files"},
}
setup_counts = {"flutter-action": 0, "setup-dart": 0, "setup-java": 0}
dart_versions = []
for wf in workflows:
    for job_id, job in wf["jobs"].items():
        where = f"{wf['path'].name}:{job_id}"
        job_if = (job["if"] or "").lower()
        check_quiet(norm_expr(job["if"]) not in ("false", "!true", "0")
                    and "always()" not in job_if
                    and "!cancelled()" not in job_if.replace(" ", "")
                    and norm_expr(job["continue-on-error"]) != "true",
                    f"{where} decorativo ou ignorando needs que falhou "
                    "(if: false/always()/!cancelled()/continue-on-error)")
        for step in job["steps"]:
            check_quiet(norm_expr(step["if"])
                        not in ("false", "!true", "0")
                        and norm_expr(step["continue-on-error"])
                        != "true",
                        f"{where}: passo com if: false/"
                        "continue-on-error: true")
            if not step["uses"]:
                continue
            action = step["uses"].split("@")[0]
            w = step["with"]
            check_quiet(action in ALLOWED_WITH
                        and set(w) <= ALLOWED_WITH.get(action, set()),
                        f"{where}: action/input fora da allowlist: "
                        f"{action} {sorted(w)}")
            if action.endswith("/flutter-action"):
                setup_counts["flutter-action"] += 1
                check_quiet(
                    w.get("flutter-version") == versions["flutter-version"]
                    and w.get("channel") == "stable",
                    f"{where}: flutter-action sem flutter-version exato/"
                    f"channel stable: {w}")
            elif action.endswith("/setup-dart"):
                setup_counts["setup-dart"] += 1
                sdk = w.get("sdk", "")
                dart_versions.append(sdk)
                check_quiet(bool(re.fullmatch(r"\d+\.\d+\.\d+", sdk)),
                            f"{where}: setup-dart sem sdk exato: {w}")
            elif action.endswith("/setup-java"):
                setup_counts["setup-java"] += 1
                check_quiet(
                    w.get("java-version") == versions["java-version"]
                    and w.get("distribution") == "temurin"
                    and norm_expr(w.get("verify-signature")) == "true"
                    and norm_expr(w.get("force-download")) == "true",
                    f"{where}: setup-java sem java-version exato/temurin/"
                    f"verify-signature+force-download: {w}")
            elif action.endswith("/checkout"):
                check_quiet((w.get("persist-credentials") or "").lower()
                            == "false",
                            f"{where}: checkout sem "
                            "persist-credentials: false")
check(setup_counts["flutter-action"] == len(declared["flutter-version"])
      and setup_counts["flutter-action"] > 0,
      "todo flutter-action declara flutter-version (contagem casa)",
      f"flutter-action={setup_counts['flutter-action']} mas "
      f"flutter-version declarados={len(declared['flutter-version'])}")
check(setup_counts["setup-java"] == len(declared["java-version"])
      and setup_counts["setup-java"] > 0,
      "todo setup-java declara java-version (contagem casa)",
      f"setup-java={setup_counts['setup-java']} mas "
      f"java-version declarados={len(declared['java-version'])}")
check(bool(dart_versions) and len(set(dart_versions)) == 1,
      f"Dart exato e unico ({dart_versions[0] if dart_versions else '-'})",
      f"Dart ausente/divergente: {sorted(set(dart_versions))}")
dart_ci = dart_versions[0] if dart_versions else None
# Qualquer persist-credentials que nao seja false, onde estiver.
for wf in workflows:
    for line in wf["lines"]:
        m = re.match(r"\s*persist-credentials:\s*(\S+)", line)
        if m:
            check_quiet(unquote(m.group(1)).lower() == "false",
                        f"{wf['path'].name}: persist-credentials "
                        f"{m.group(1)!r} (so false e aceito)")

# --- pub: lockfile obrigatorio, nada que mexa no lockfile ----------
def check_pub(text, where):
    joined = re.sub(r"\\\s*\n", " ", text)
    for segment in re.split(r"[;\n]|&&|\|\|", joined):
        seg = re.sub(r"\s+", " ", segment)
        if re.search(r"\bpub (upgrade|add|remove)\b", seg) \
                or "packages get" in seg:
            fail(f"{where}: comando que mexe no lockfile: {seg.strip()!r}")
        elif re.search(r"\bpub get\b", seg):
            check_quiet(re.search(r"--enforce-lockfile(?!=(false|no)\b)",
                                  seg) is not None,
                        f"{where}: pub get sem --enforce-lockfile: "
                        f"{seg.strip()!r}")


for wf in workflows:
    check_pub("\n".join(wf["lines"]), wf["path"].name)

# --- Dockerfile: FROM exato e casado com o CI ----------------------
dockerfile = root / "server" / "Dockerfile"
df_raw = dockerfile.read_text(encoding="utf-8") if dockerfile.exists() else ""
check(bool(df_raw), "server/Dockerfile presente", "server/Dockerfile ausente")
df_lines = [l for l in df_raw.splitlines()
            if not l.strip().startswith("#")]
check_pub("\n".join(df_lines), "Dockerfile")
froms = []
for line in df_lines:
    m = re.match(r"\s*FROM\s+(?:--platform=\S+\s+)?(\S+)", line, re.I)
    if m:
        froms.append(m.group(1))
allowed_froms = {f"dart:{dart_ci}", "debian:trixie-slim"}
check(sorted(froms) == sorted(allowed_froms),
      f"Dockerfile FROM exatos {sorted(froms)}",
      f"Dockerfile FROM fora do pin exato {sorted(allowed_froms)}: {froms}")

# --- Permissoes/concorrencia: declaradas, write so onde ja existe --
ALLOWED_WRITE = {("codeql.yml", None, "security-events"),
                 ("ci.yml", "create-release", "contents")}
for wf in workflows:
    name = wf["path"].name
    check("permissions" in wf["top"] and "concurrency" in wf["top"],
          f"{name} declara permissions e concurrency",
          f"{name} sem permissions/concurrency no topo")
    check(not re.search(r"permissions:\s*(write-all|read-all)\b",
                        "\n".join(wf["lines"])),
          f"{name} sem permissions write-all/read-all",
          f"{name} com permissions write-all/read-all")
    scopes = [(None, wf["top_permissions"])] + \
        [(jid, j["permissions"]) for jid, j in wf["jobs"].items()]
    for job_id, perms in scopes:
        for scope, value in perms.items():
            if value == "write":
                check_quiet((name, job_id, scope) in ALLOWED_WRITE,
                            f"{name}:{job_id or 'topo'} write nao "
                            f"previsto em {scope}")
            else:
                check_quiet(value in ("read", "none"),
                            f"{name}:{job_id or 'topo'} {scope}: "
                            f"{value!r}")

# --- Gate Etapa 3: required check e job de verdade -----------------
ruleset_path = root / "deploy" / "github-ruleset-main.json"
contexts = []
data = {}
try:
    data = json.loads(ruleset_path.read_text(encoding="utf-8"))
    for rule in data["rules"]:
        if rule["type"] == "required_status_checks":
            contexts += [c["context"] for c in
                         rule["parameters"]["required_status_checks"]]
except Exception as exc:  # ruleset ilegivel nao passa calado
    fail(f"ruleset ilegivel: {exc}")
# Integridade da proposta: enforcement desligado, bypass novo,
# integration_id trocado (check homonimo de outro app), strict
# desligado ou contexto removido nao passam com a guarda verde.
EXPECTED_CONTEXTS = ["Server Analyze & Test", "Flutter Analyze & Test",
                     "Deploy Tests", "Analyze (actions)",
                     "Analyze (c-cpp)", "Analyze (java-kotlin)",
                     "Analyze (swift)"]
check(contexts == EXPECTED_CONTEXTS,
      f"ruleset com os {len(EXPECTED_CONTEXTS)} required checks "
      "(incl. Deploy Tests)",
      f"ruleset required checks divergem do esperado: {contexts}")
try:
    status_rules = [r for r in data["rules"]
                    if r["type"] == "required_status_checks"]
    check(data.get("enforcement") == "active"
          and data.get("target") == "branch"
          and data["conditions"]["ref_name"] == {
              "exclude": [], "include": ["refs/heads/main"]}
          and data.get("bypass_actors") == [{
              "actor_id": 5, "actor_type": "RepositoryRole",
              "bypass_mode": "always"}]
          and {"deletion", "non_fast_forward", "pull_request"}
          <= {r["type"] for r in data["rules"]}
          and len(status_rules) == 1
          and status_rules[0]["parameters"][
              "strict_required_status_checks_policy"] is True
          and all(c.get("integration_id") == 15368 for c in
                  status_rules[0]["parameters"][
                      "required_status_checks"]),
          "ruleset integro (active/main/bypass so admin/strict/"
          "integration_id GitHub Actions)",
          "ruleset enfraquecido (enforcement/bypass/strict/"
          f"integration_id): {data.get('enforcement')}/"
          f"{data.get('bypass_actors')}")
except Exception as exc:
    fail(f"ruleset sem estrutura esperada: {exc}")
# Gate de deploy no servidor em sincronia com o ruleset.
auto_deploy = root / "deploy" / "auto-deploy.sh"
m = re.search(r"REQUIRED_CHECKS:-([^}]*)\}",
              auto_deploy.read_text(encoding="utf-8")
              if auto_deploy.exists() else "")
check(m is not None and m.group(1).split(",") == EXPECTED_CONTEXTS,
      "REQUIRED_CHECKS do auto-deploy em sincronia com o ruleset",
      "REQUIRED_CHECKS do auto-deploy diverge do ruleset: "
      f"{m.group(1) if m else 'ausente'}")
job_names = {job["name"] for wf in workflows for job in wf["jobs"].values()}
for ctx in contexts:
    check(ctx in job_names, f"required check e job presente: {ctx}",
          f"required check sumiu/renomeou/so em comentario: {ctx}")
# Job de required check nao pode ser decorativo: if restritivo pula
# o job em PR, continue-on-error mascara a falha, strategy/matrix
# renomeia o check reportado e uses (reusable) troca o job inteiro.
for wf in workflows:
    for job_id, job in wf["jobs"].items():
        if job["name"] not in EXPECTED_CONTEXTS:
            continue
        where = f"{wf['path'].name}:{job_id} ({job['name']})"
        check_quiet(job["if"] is None
                    and norm_expr(job["continue-on-error"])
                    in ("", "false")
                    and "strategy" not in job["keys"]
                    and job["uses"] is None,
                    f"{where} decorativo: if={job['if']!r} "
                    f"continue-on-error={job['continue-on-error']!r} "
                    f"keys={job['keys']}")
        for step in job["steps"]:
            check_quiet(step["if"] is None
                        and norm_expr(step["continue-on-error"])
                        in ("", "false"),
                        f"{where}: passo decorativo if={step['if']!r} "
                        "continue-on-error="
                        f"{step['continue-on-error']!r}")
            # Mascaramento: o passo roda, o comando falha e o job
            # reporta verde mesmo assim. Comentario de linha inteira
            # sai antes; o resto e fail-closed.
            run_code = "\n".join(
                l for l in step["run"].splitlines()
                if not l.strip().startswith("#"))
            for pattern in (r"\|\|\s*(true|:|exit\s+0)\b",
                            r"(?m)(^|;)\s*exit\s+0\b",
                            r"\bset\s+\+e\b"):
                check_quiet(
                    re.search(pattern, run_code) is None,
                    f"{where}: passo mascara falha ({pattern}): "
                    f"{run_code.strip()[:120]!r}")

# --- Deploy Tests: roda os 3 testes e gateia a release -------------
deploy = ci["jobs"].get("deploy-tests") if ci else None
check(deploy is not None and deploy["name"] == "Deploy Tests",
      "job deploy-tests (Deploy Tests) presente no ci.yml",
      "job deploy-tests ausente/renomeado no ci.yml")
if deploy is not None:
    run_text = "\n".join(s["run"] for s in deploy["steps"])
    for script in ("test-auto-deploy.sh", "test-etapa9-persistencia.sh",
                   "test-etapa10-ci-reprodutivel.sh"):
        check(f"deploy/tests/{script}" in run_text,
              f"Deploy Tests roda {script}",
              f"Deploy Tests nao roda {script} (comentario nao conta)")
    check(deploy["if"] is None and not deploy["needs"],
          "Deploy Tests sem if/needs (roda em PR e push)",
          f"Deploy Tests com if={deploy['if']!r} needs={deploy['needs']} "
          "(gate furado: needs so-de-push pularia o job no PR)")
    for job_id in ("build-apk", "build-windows", "build-web",
                   "build-linux", "build-macos", "create-release"):
        job = ci["jobs"].get(job_id)
        check(job is not None and "deploy-tests" in job["needs"],
              f"{job_id} tem deploy-tests no needs",
              f"{job_id} sem deploy-tests no needs "
              f"({job['needs'] if job else 'job ausente'})")

# --- Dependabot: ecosystem+directory exatos, manifesto presente ----
# directory errado = bump que nunca vem (docker fora de /server nao
# acha o Dockerfile; pub fora de /app//server nao acha o pubspec).
dependabot = root / ".github" / "dependabot.yml"
dep_entries = []
dep_current = None
for line in (dependabot.read_text(encoding="utf-8")
             if dependabot.exists() else "").splitlines():
    line = strip_comment(line).rstrip()
    m = re.match(r"\s*-\s*package-ecosystem:\s*(\S+)", line)
    if m:
        dep_current = {"package-ecosystem": unquote(m.group(1))}
        dep_entries.append(dep_current)
        continue
    m = re.match(r"\s+(directory|interval):\s*(\S+)", line)
    if m and dep_current is not None:
        dep_current[m.group(1)] = unquote(m.group(2))
EXPECTED_DEP = {("github-actions", "/"), ("pub", "/app"),
                ("pub", "/server"), ("docker", "/server")}
dep_pairs = {(e.get("package-ecosystem"), e.get("directory"))
             for e in dep_entries}
check(dep_pairs == EXPECTED_DEP
      and len(dep_entries) == len(EXPECTED_DEP)
      and all(e.get("interval") == "weekly" for e in dep_entries),
      "Dependabot ecosystem+directory exatos (actions /, pub "
      "/app+/server, docker /server, weekly)",
      f"Dependabot divergente: {sorted(str(e) for e in dep_entries)}")
for ecosystem, directory in sorted(EXPECTED_DEP):
    manifest = {"github-actions": ".github/workflows",
                "pub": "pubspec.yaml",
                "docker": "Dockerfile"}[ecosystem]
    target = root / directory.lstrip("/") / manifest
    check_quiet(target.exists(),
                f"Dependabot {ecosystem} {directory} sem manifesto "
                f"({manifest} ausente: bump nunca vem)")

# --- Shellcheck/Docker no Deploy Tests, resto deferido por escrito -
if deploy is not None:
    deploy_run = "\n".join(s["run"] for s in deploy["steps"])
    check("apt-get install -y shellcheck" in deploy_run,
          "Deploy Tests instala shellcheck (sem skip silencioso)",
          "Deploy Tests sem instalar shellcheck (lint pulado no CI)")
    check("docker build" in deploy_run and "server" in deploy_run
          and "/healthz" in deploy_run,
          "Deploy Tests builda Docker do servidor + smoke /healthz",
          "Deploy Tests sem build Docker/smoke (imagem so no deploy)")
check(ci is not None and "deferido por escrito" in ci["raw"]
      and "actionlint" in ci["raw"] and "SHA256SUMS" in ci["raw"]
      and "dry-run" in ci["raw"],
      "restante do escopo da etapa 10 deferido no cabecalho do ci.yml",
      "deferimento do escopo restante sumiu do ci.yml")

# --- Residual declarado nao some -----------------------------------
check(ci is not None and "Residual declarado" in ci["raw"]
      and "distributionSha256Sum" in ci["raw"]
      and "digest" in ci["raw"],
      "residual declarado no cabecalho do ci.yml",
      "residual nao declarado no ci.yml (runner/apt/digest/cache/Gradle)")
check("Residual declarado" in df_raw,
      "residual declarado no server/Dockerfile",
      "residual nao declarado no server/Dockerfile")

ok(f"{quiet_ok} conferencias por item (runner/setup/checkout/pub/"
   "permissoes) sem falha" if not any(not p for p, _ in results)
   else f"{quiet_ok} conferencias por item ok (falhas acima)")

print()
for passed, msg in results:
    print(f"{'ok' if passed else 'FAIL'} - {msg}")
fails = sum(1 for passed, _ in results if not passed)
print(f"\netapa10: {len(results) - fails} grupos ok "
      f"(+{quiet_ok} itens), {fails} falhas")
sys.exit(1 if fails else 0)
PYEOF
