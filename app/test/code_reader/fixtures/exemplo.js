function calcularFrete(peso, destino) {
  const taxaBase = 10;
  if (peso > 30 && destino !== "local") {
    return taxaBase + peso * 1.5;
  } else if (peso === 0) {
    return 0;
  }
  const ajustar = (valor) => valor * 1.1;
  return ajustar(taxaBase);
}
