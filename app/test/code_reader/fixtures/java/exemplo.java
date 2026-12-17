public class Frete {
    public static double calcularFrete(double peso, String destino) {
        double taxaBase = 10;
        if (peso > 30 && !destino.equals("local")) {
            return taxaBase + peso * 1.5;
        } else if (peso == 0) {
            return 0;
        }
        Function<Double, Double> ajustar = valor -> valor * 1.1;
        return ajustar.apply(taxaBase);
    }
}
