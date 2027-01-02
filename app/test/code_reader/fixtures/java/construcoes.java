package br.acessilia.exemplo;

import java.util.List;
import java.util.function.*;

/** Um pedido. */
@Entity
public class Pedido extends Base implements Comparable<Pedido>, Serializable {
    private static final int LIMITE = 100;
    private final List<Item> itens = new ArrayList<>();

    public Pedido(List<Item> itens) {
        super();
        this.itens.addAll(itens);
    }

    @Override
    public int compareTo(Pedido outro) {
        return Integer.compare(total(), outro.total());
    }

    public int total(int... extras) throws IllegalStateException {
        int soma = 0;
        for (int i = 0; i < itens.size(); i++) {
            soma += itens.get(i).preco;
        }
        for (Item item : itens) {
            soma++;
        }
        while (soma > LIMITE) {
            soma -= 10;
        }
        do {
            soma--;
        } while (soma < 0);
        return soma;
    }

    String classificar(Object obj, int nivel) {
        switch (nivel) {
            case 1:
                return "baixo";
            case 2, 3:
                return "médio";
            default:
                break;
        }
        String r = switch (nivel) {
            case 4 -> "alto";
            default -> {
                yield "outro";
            }
        };
        if (obj instanceof String s && !s.isEmpty()) {
            return (String) obj;
        }
        String t = nivel > 5 ? "sim" : null;
        int[] numeros = new int[] {1, 2, 3};
        numeros[0] = 'a';
        try (var leitor = new Leitor(arquivo)) {
            leitor.ler();
        } catch (IOException | RuntimeException e) {
            throw new IllegalStateException("falhou", e);
        } finally {
            fechar();
        }
        Runnable tarefa = () -> {
            System.out.println(r);
        };
        Function<String, Integer> tamanho = String::length;
        assert nivel >= 0 : "negativo";
        synchronized (this) {
            contador = contador << 2;
        }
        externo:
        for (int a : numeros) {
            if (a == 2) continue externo;
            if (a == 3) break externo;
        }
        String bloco = """
            texto em bloco
            """;
        return r;
    }

    interface Forma {
        double area();
    }

    enum Cor { VERMELHO, VERDE }

    record Ponto(int x, int y) {}
}
