def calcular_frete(peso, destino):
    taxa_base = 10
    if peso > 30 and destino != "local":
        return taxa_base + peso * 1.5
    elif peso == 0:
        return 0
    ajustar = lambda valor: valor * 1.1
    return ajustar(taxa_base)
