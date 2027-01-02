# Espelha a ligação FFI do Dart (tree_sitter_ffi.dart): mesmas structs e chamadas.
# Uso: python3 tool/code_reader/ffi_layout_check.py build/native/libtree_sitter_acessilia.so
# Mirrors the Dart FFI binding (same structs, same calls) to validate layout and UTF-16 handling.
import ctypes as C
import sys
lib = C.CDLL(sys.argv[1] if len(sys.argv) > 1 else 'build/native/libtree_sitter_acessilia.so')
class TSPoint(C.Structure): _fields_=[('row',C.c_uint32),('column',C.c_uint32)]
class TSNode(C.Structure): _fields_=[('context',C.c_uint32*4),('id',C.c_void_p),('tree',C.c_void_p)]
class TSInputEdit(C.Structure): _fields_=[('start_byte',C.c_uint32),('old_end_byte',C.c_uint32),('new_end_byte',C.c_uint32),('start_point',TSPoint),('old_end_point',TSPoint),('new_end_point',TSPoint)]
f=lambda n,r,a: (setattr(getattr(lib,n),'restype',r), setattr(getattr(lib,n),'argtypes',a))
f('ts_parser_new',C.c_void_p,[]); f('tree_sitter_javascript',C.c_void_p,[])
f('ts_parser_set_language',C.c_bool,[C.c_void_p,C.c_void_p])
f('ts_parser_parse_string_encoding',C.c_void_p,[C.c_void_p,C.c_void_p,C.c_char_p,C.c_uint32,C.c_int32])
f('ts_tree_root_node',TSNode,[C.c_void_p]); f('ts_tree_edit',None,[C.c_void_p,C.POINTER(TSInputEdit)])
f('ts_node_type',C.c_char_p,[TSNode]); f('ts_node_start_byte',C.c_uint32,[TSNode]); f('ts_node_end_byte',C.c_uint32,[TSNode])
f('ts_node_start_point',TSPoint,[TSNode]); f('ts_node_end_point',TSPoint,[TSNode])
f('ts_node_child_count',C.c_uint32,[TSNode]); f('ts_node_child',TSNode,[TSNode,C.c_uint32])
f('ts_node_is_named',C.c_bool,[TSNode]); f('ts_node_is_missing',C.c_bool,[TSNode])
f('ts_node_field_name_for_child',C.c_char_p,[TSNode,C.c_uint32])
p=lib.ts_parser_new(); assert lib.ts_parser_set_language(p, lib.tree_sitter_javascript())
def parse(src, old=None):
    b=src.encode('utf-16-le'); return lib.ts_parser_parse_string_encoding(p, old, b, len(b), 1)
def walk(n, field=None, d=0, out=None):
    out = [] if out is None else out
    t=lib.ts_node_type(n).decode(); s=lib.ts_node_start_byte(n)//2; e=lib.ts_node_end_byte(n)//2
    sp=lib.ts_node_start_point(n)
    if lib.ts_node_is_named(n): out.append(('  '*d)+f"{field+': ' if field else ''}{t} [{sp.row}:{sp.column//2}] {s}-{e}")
    for i in range(lib.ts_node_child_count(n)):
        fn=lib.ts_node_field_name_for_child(n,i)
        walk(lib.ts_node_child(n,i), fn.decode() if fn else None, d+1, out)
    return out
src='const ação = "olá";\nif (ação) { f(ação); }\n'
t=parse(src); print('\n'.join(walk(lib.ts_tree_root_node(t))))
print('slice check:', repr(src[14:19]))
# incremental edit: replace "f(ação)" with "g(ação, 1)"
start=src.index('f(ação)'); old_end=start+1; new=src[:start]+'g'+src[start+1:]
e=TSInputEdit(start*2,old_end*2,(start+1)*2,TSPoint(1,(start-src.rindex('\n',0,start)-1)*2),TSPoint(1,(old_end-src.rindex('\n',0,start)-1)*2),TSPoint(1,(start+1-src.rindex('\n',0,start)-1)*2))
lib.ts_tree_edit(t, C.byref(e)); t2=parse(new, t); print([l for l in walk(lib.ts_tree_root_node(t2)) if 'function:' in l])
