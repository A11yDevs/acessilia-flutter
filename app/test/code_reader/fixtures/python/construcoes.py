# comentário
import os
from math import sqrt as raiz, pi
class Pedido(Base):
    """Um pedido."""
    def total(self, itens, *extras, desconto=0, **kw):
        return sum(i.preco for i in itens) - desconto
for i in range(n):
    soma += lista[i]
for chave, valor in itens.items():
    print(chave, valor)
while not pronto:
    pronto = verificar()
r = "sim" if ok else f"não {x}"
try:
    f()
except ValueError as e:
    raise Erro(e) from e
finally:
    fechar()
with open("a.txt") as arq:
    dados = arq.read()
async def carregar():
    d = await buscar({"id": 1, "nome": nome})
    return [*d, None, True]
@decorador
def anotada(x: int, y: str = "a") -> bool:
    pass
a = b is not None and "z" not in c
x = obj.campo or 3
pares = [n * 2 for n in lista if n % 2 == 0]
assert x > 0, "negativo"
del d[0]
global_var: int = 5
match cor:
    case "azul":
        pintar()
    case _:
        nada()
