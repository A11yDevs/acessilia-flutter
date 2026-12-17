class A:
    @property
    async def f(self, *, k=1, **kw): ...
async def g():
    async with a as b, c:
        pass
    async for x in y:
        yield x
    else:
        pass
from . import q
from .m import *
import a.b as c, d
x = y = 1
a, b = b, a
lambda: 0
print(*args, **kw, sep="")
s = a[1:2]
try:
    pass
except (A, B):
    pass
else:
    pass
