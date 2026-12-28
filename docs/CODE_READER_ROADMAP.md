# 📋 Roadmap: Módulo de Leitura de Código Acessível

> **Status**: ⏸️ Pausado — aguardando decisão do mantenedor
> (retomar, rebasear a branch `feature/leitor-codigo-acessivel`
> ou fechar as issues). Triagem da etapa 14 (27/12/2026): nada
> foi fechado nem retomado sem essa decisão; este documento é o
> registro do plano original de 17/12/2026.
> **Iniciado**: 17 de Dezembro de 2026  
> **Total de Issues**: 25  
> **Labels**: `code-reader`, `accessibility`, `multi-language`

## 🎯 Visão Geral

Desenvolver um módulo de leitura de código acessível para o Acessilia Flutter, permitindo que pessoas com deficiência visual naveguem e compreendam código-fonte de diferentes linguagens de programação, funcionando como um **"VSCode acessível"**.

### Objetivos Principais

- ✅ Navegação estrutural por árvore sintática (CST/AST)
- ✅ Verbalização de código em português brasileiro
- ✅ Feedback sonoro (earcons) para navegação
- ✅ Suporte a múltiplas linguagens de programação
- ✅ Integração com leitores de tela (NVDA, TalkBack, VoiceOver, JAWS)
- ✅ Sem dependência de código nativo (FFI)

## 📊 Issues Criadas

### 🏗️ Fundação (P0) - Prioridade Máxima

| Issue | Título | Labels |
|-------|--------|--------|
| [#1](https://github.com/A11yDevs/acessilia-flutter/issues/1) | Arquitetura do Módulo | `code-reader`, `enhancement`, `documentation` |
| [#2](https://github.com/A11yDevs/acessilia-flutter/issues/2) | Parser com tree_sitter_dart (Sem FFI) | `code-reader`, `enhancement`, `multi-language` |
| [#3](https://github.com/A11yDevs/acessilia-flutter/issues/3) | Suporte a Múltiplas Linguagens | `code-reader`, `enhancement`, `multi-language` |
| [#4](https://github.com/A11yDevs/acessilia-flutter/issues/4) | Acessibilidade Completa (WAI-ARIA) | `code-reader`, `accessibility`, `enhancement` |
| [#5](https://github.com/A11yDevs/acessilia-flutter/issues/5) | Motor de Verbalização em Português | `code-reader`, `enhancement`, `accessibility` |

### 🎨 Interface e Experiência (P1)

| Issue | Título | Labels |
|-------|--------|--------|
| [#6](https://github.com/A11yDevs/acessilia-flutter/issues/6) | Sistema de Earcons | `code-reader`, `enhancement`, `accessibility` |
| [#7](https://github.com/A11yDevs/acessilia-flutter/issues/7) | Editor de Código Integrado | `code-reader`, `enhancement` |
| [#14](https://github.com/A11yDevs/acessilia-flutter/issues/14) | Temas e Personalização | `code-reader`, `enhancement`, `accessibility` |

### 🔌 Integrações (P2)

| Issue | Título | Labels |
|-------|--------|--------|
| [#8](https://github.com/A11yDevs/acessilia-flutter/issues/8) | LSP (Language Server Protocol) | `code-reader`, `enhancement`, `help wanted` |
| [#13](https://github.com/A11yDevs/acessilia-flutter/issues/13) | Integração com SDUI | `code-reader`, `enhancement` |
| [#17](https://github.com/A11yDevs/acessilia-flutter/issues/17) | Múltiplos Arquivos | `code-reader`, `enhancement`, `help wanted` |
| [#18](https://github.com/A11yDevs/acessilia-flutter/issues/18) | Autocompletar Acessível | `code-reader`, `enhancement`, `accessibility` |

### 🚀 Funcionalidades Avançadas (P3)

| Issue | Título | Labels |
|-------|--------|--------|
| [#15](https://github.com/A11yDevs/acessilia-flutter/issues/15) | Modo de Ensinagem | `code-reader`, `enhancement`, `good first issue` |
| [#16](https://github.com/A11yDevs/acessilia-flutter/issues/16) | Exportação e Compartilhamento | `code-reader`, `enhancement` |
| [#19](https://github.com/A11yDevs/acessilia-flutter/issues/19) | Debugging Auditivo | `code-reader`, `enhancement`, `help wanted` |
| [#20](https://github.com/A11yDevs/acessilia-flutter/issues/20) | Colaboração e Revisão | `code-reader`, `enhancement`, `help wanted` |
| [#21](https://github.com/A11yDevs/acessilia-flutter/issues/21) | Análise Estática | `code-reader`, `enhancement`, `help wanted` |
| [#22](https://github.com/A11yDevs/acessilia-flutter/issues/22) | Integração com Git | `code-reader`, `enhancement`, `help wanted` |

### 🧪 Qualidade (Contínuo)

| Issue | Título | Labels |
|-------|--------|--------|
| [#9](https://github.com/A11yDevs/acessilia-flutter/issues/9) | Testes Abrangentes | `code-reader`, `enhancement`, `good first issue` |
| [#10](https://github.com/A11yDevs/acessilia-flutter/issues/10) | Documentação | `code-reader`, `documentation` |
| [#11](https://github.com/A11yDevs/acessilia-flutter/issues/11) | Performance | `code-reader`, `enhancement`, `help wanted` |
| [#12](https://github.com/A11yDevs/acessilia-flutter/issues/12) | Testes com Leitores de Tela | `code-reader`, `accessibility`, `help wanted` |
| [#24](https://github.com/A11yDevs/acessilia-flutter/issues/24) | Testes de Usabilidade | `code-reader`, `accessibility`, `help wanted` |

### 🔮 Futuro

| Issue | Título | Labels |
|-------|--------|--------|
| [#23](https://github.com/A11yDevs/acessilia-flutter/issues/23) | Plugins e Extensões | `code-reader`, `enhancement`, `help wanted` |
| [#25](https://github.com/A11yDevs/acessilia-flutter/issues/25) | Roadmap e Versões | `code-reader`, `documentation` |

## 🎯 Versões Planejadas

### v0.1.0 - MVP (Minimum Viable Product)
**Objetivo**: Leitor de código funcional com as linguagens principais

- ✅ Parser com tree_sitter_dart (JavaScript, Python, Java)
- ✅ Navegação por árvore WAI-ARIA
- ✅ Regras de verbalização em português
- ✅ Earcons básicos
- ✅ Editor simples
- ✅ Testes com leitores de tela

**Issues Relacionadas**: #1, #2, #3, #4, #5, #6, #7, #9, #12

---

### v0.2.0 - Expansão de Linguagens
**Objetivo**: Mais linguagens e melhorias de UX

- ✅ Suporte a Dart, C, C++, C#, Go, Rust
- ✅ Melhorias de performance
- ✅ Temas claro/escuro
- ✅ Autocompletar acessível

**Issues Relacionadas**: #3, #11, #14, #18

---

### v0.3.0 - LSP e Recursos Avançados
**Objetivo**: Recursos avançados de IDE

- ✅ Integração com LSP
- ✅ Ir para definição
- ✅ Encontrar referências
- ✅ Diagnósticos em tempo real

**Issues Relacionadas**: #8, #19, #21

---

### v0.4.0 - Colaboração
**Objetivo**: Trabalho em equipe

- ✅ Comentários no código
- ✅ Revisão de código
- ✅ Histórico de mudanças
- ✅ Notificações

**Issues Relacionadas**: #20, #22

---

### v1.0.0 - Lançamento Oficial
**Objetivo**: Produto completo e estável

- ✅ Documentação completa
- ✅ Exemplos e tutoriais
- ✅ Testes de usabilidade
- ✅ Performance otimizada
- ✅ Plugins

**Issues Relacionadas**: #10, #15, #16, #23, #24

## 🔧 Stack Tecnológico

### Dependências Principais

```yaml
dependencies:
  flutter:
    sdk: flutter
  
  # Tree-sitter puro em Dart (SEM FFI!)
  tree_sitter_dart: ^0.1.1
  
  # Editor de código
  code_editor: ^3.0.0  # ou re_editor: ^0.10.0
  
  # Syntax highlighting
  highlight: ^0.7.0
  flutter_highlight: ^0.7.0
  
  # LSP (opcional, para v0.3.0)
  lsp: ^0.1.1
  
  # Parser alternativo (se necessário)
  petitparser: ^7.3.0
```

### Linguagens Suportadas (tree_sitter_dart)

- ✅ JavaScript/TypeScript
- ✅ Python
- ✅ Java
- ✅ Dart
- ✅ C/C++
- ✅ C#
- ✅ Go
- ✅ Rust
- ✅ PHP
- ✅ Ruby
- ✅ Swift
- ✅ Kotlin
- E mais...

## 📚 Referências

### Documentação

- [WAI-ARIA TreeView Pattern](https://www.w3.org/WAI/ARIA/apg/patterns/treeview/)
- [Tree-sitter](https://tree-sitter.github.io/tree-sitter/)
- [tree_sitter_dart](https://pub.dev/packages/tree_sitter_dart)
- [Language Server Protocol](https://microsoft.github.io/language-server-protocol/)

### Leitores de Tela

- [NVDA](https://www.nvaccess.org/)
- [TalkBack](https://www.android.com/accessibility/talkback/)
- [VoiceOver](https://www.apple.com/accessibility/vo/)
- [JAWS](https://www.freedomscientific.com/products/software/jaws/)

### Branch Atual

- [`feature/leitor-codigo-acessivel`](https://github.com/A11yDevs/acessilia-flutter/tree/feature/leitor-codigo-acessivel)

## 🤝 Como Contribuir

1. **Escolha uma issue** da lista acima
2. **Comente na issue** que vai trabalhar nela
3. **Faça um fork** do repositório
4. **Crie uma branch** para a feature
5. **Implemente** com testes
6. **Submeta um Pull Request**

### Boas Práticas

- ✅ Escreva testes para novas funcionalidades
- ✅ Documente código complexo
- ✅ Siga os padrões WAI-ARIA
- ✅ Teste com leitores de tela
- ✅ Atualize a documentação

## 📝 Próximos Passos

1. **Revisar e priorizar** as issues criadas
2. **Definir milestones** para cada versão
3. **Atribuir issues** para contribuidores
4. **Começar pelo MVP** (v0.1.0)
5. **Coletar feedback** continuamente
6. **Iterar e melhorar** baseando-se no feedback

## 🔗 Links Úteis

- [Repositório Principal](https://github.com/A11yDevs/acessilia-flutter)
- [Todas as Issues do Code Reader](https://github.com/A11yDevs/acessilia-flutter/issues?q=label%3Acode-reader)
- [Issues para Iniciantes](https://github.com/A11yDevs/acessilia-flutter/issues?q=label%3A%22good+first+issue%22+label%3Acode-reader)
- [Issues que Precisam de Ajuda](https://github.com/A11yDevs/acessilia-flutter/issues?q=label%3A%22help+wanted%22+label%3Acode-reader)

---

**Última Atualização**: 17 de Dezembro de 2026  
**Mantido por**: Equipe Acessilia  
**Licença**: Veja [LICENSE](../LICENSE)
