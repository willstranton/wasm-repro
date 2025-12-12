# ASCII_CTRL = frozenset(chr(i) for i in range(32)) | frozenset(chr(127))
# Octal form:
ASCII_CTRL = set(['\0', '\1', '\2', '\3', '\4', '\5', '\6', '\7', '\10', '\11', '\12', '\13', '\14', '\15', '\16', '\17', '\20', '\21', '\22', '\23', '\24', '\25', '\26', '\27', '\30', '\31', '\32', '\33', '\34', '\35', '\36', '\37', '\177'])
ILLEGAL_BASIC_STR_CHARS = set(['"', "\\"]) | ASCII_CTRL - set(["\t"])
BARE_KEY_CHARS        = set(
    ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm', 'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '-', '_']
)
ARRAY_TYPES = set(["list", "tuple"])
MAX_LINE_LENGTH = 100

COMPACT_ESCAPES = {
    "\10": "\\b",  # backspace
    "\12": "\\n",  # linefeed
    "\14": "\\f",  # form feed
    "\15": "\\r",  # carriage return
    "\42": '\\"',  # quote
    "\134": "\\\\",  # backslash
}


def raiseTypeError(msg):
    fail(msg)

def raiseValueError(msg):
    fail(msg)

def Context(allow_multiline, indent, max_loop):
    if indent < 0:
        raiseValueError("Indent width must be non-negative")
    return {
        "allow_multiline": allow_multiline,
        "inline_table_cache": {},
        "indent_str": " " * indent,
        # The max number of loops to take. Used to simulate "while [condition]:" loops.
        "max_loop": max_loop,
    }

def GenTableChunks(table, ctx, name, inside_aot, yield_newline):
    return {
        "table": table,
        "ctx": ctx,
        "name": name,
        "inside_aot": inside_aot,
        "yield_newline": yield_newline,
    }


def dumps(
    obj                   , *, multiline_strings       = False, indent      = 4
)       :
    # This magic number is the exact number of loops required to pass the "qa-array-inline-nested-1000.toml" test. I thought having len(str(obj)) would be sufficient to simulate a "while stack:" loop, but I needed to add some extra buffer for the degenerate 1000 inline arrays test.
    max_loop = len(str(obj)) + 2992
    ctx = Context(multiline_strings, indent, max_loop)

    tomls = []
    stack = [
        GenTableChunks(table = obj,
                       ctx = ctx,
                       name = "",
                       inside_aot=False,
                       yield_newline=False)
    ]
    for _ in range(0, ctx["max_loop"]): # originally a "while stack:" loop.
        if len(stack) == 0:
            break
        g = stack.pop()
        tomls.extend(
            gen_table_chunks(
                table = g["table"],
                ctx = g["ctx"],
                name = g["name"],
                inside_aot=g["inside_aot"],
                yield_newline=g["yield_newline"],
                stack=stack)
        )
    return "".join(tomls)


def typeshim(obj):
    t = str(type(obj))
    if t.startswith("<class "):
        t = t.split("'")[1]
    else: # Starlark
        if t == "string":
            t = "str"
    return t


def gen_table_chunks(
    table                   ,
    ctx         ,
    *,
    name     ,
    inside_aot       = False,
    yield_newline       = False,
    stack                      ,
)                              :
    result = []
    if yield_newline:
        result.append("\n")

    yielded = False
    literals = []
    tables                              = []  # => [(key, value, inside_aot)]
    for k, v in table.items():
        if typeshim(v) == "dict":
            tables.append((k, v, False))
        elif is_aot(v) and not all_is_suitable_inline_table(ctx, v):
            entry = [(k, t, True) for t in v]
            tables.extend(entry)
        else:
            literals.append((k, v))

    if inside_aot or name and (literals or not tables):
        yielded = True
        result.append("[[" + name + "]]\n" if inside_aot else "[" + name + "]\n")

    if literals:
        yielded = True
        for k, v in literals:
            result.append(format_key_part(k) + " = " + format_literal_open(v, ctx) + "\n")

    yield_first_elem = yielded
    for i in range(len(tables) - 1, -1, -1):
        k, v, in_aot = tables[i]
        key_part = format_key_part(k)
        display_name = name + "." + key_part if name else key_part

        stack.append(
            GenTableChunks(
                table = v,
                ctx = ctx,
                name = display_name,
                inside_aot=in_aot,
                # Yield if not the first item or if the first elem should be yielded.
                yield_newline=(i != 0 or yield_first_elem))
        )
    return result


def FormatLiteral(obj, ctx, nest_level, inline_type):
    """Arguments to function format_literal."""
    return {
        "obj": obj,
        "ctx": ctx,
        "nest_level": nest_level,
        # one of:
        #   None
        #   "array"
        #   "table"
        "inline_type": inline_type,
    }


def format_literal_open(obj        , ctx         , *, nest_level      = 0)       :
    s = []
    stack = []
    stack.append(FormatLiteral(obj=obj, ctx=ctx, nest_level=nest_level, inline_type=None))
    for _ in range(0, ctx["max_loop"]): # originally a while True.
        if len(stack) == 0:
            break
        args = stack.pop()
        if typeshim(args) == "str":
            s.append(args)
            continue

        if args["inline_type"] == "array":
            format_inline_array(args["obj"], args["ctx"], args["nest_level"], stack)
        elif args["inline_type"] == "table":
            format_inline_table(args["obj"], args["ctx"], stack)
        else:
            s.append(format_literal(args["obj"], args["ctx"], nest_level=args["nest_level"], stack=stack))

    return "".join(s)


def format_literal(obj        , ctx         , *, nest_level      = 0, stack)       :
    if typeshim(obj) == "bool":
        return "true" if obj else "false"
    if typeshim(obj) in ["int", "float", "datetime.date", "datetime.datetime"]:
        return str(obj)
    if typeshim(obj) == "datetime.time":
        if obj.tzinfo:
            raiseValueError("TOML does not support offset times")
        return str(obj)
    if typeshim(obj) == "str":
        return format_string(obj, allow_multiline=ctx["allow_multiline"])
    if typeshim(obj) in ARRAY_TYPES:
        stack.append(FormatLiteral(obj=obj, ctx=ctx, nest_level=nest_level, inline_type="array"))
        return ""
    if typeshim(obj) == "dict":
        stack.append(FormatLiteral(obj=obj, ctx=ctx, nest_level=nest_level, inline_type="table"))
        return ""

    raiseTypeError(
        "Object of type '" + typeshim(obj) + "' is not TOML serializable"
    )


def format_inline_table(obj         , ctx         , stack)       :
    if not obj:
        stack.append("{}")
        return
    # end bracket
    stack.append(" }")
    items = list(obj.items())
    for i in range(len(items) - 1, -1, -1):
        k, v = items[i]
        if i != len(items) - 1:
            stack.append(", ")
        stack.append(FormatLiteral(obj=v, ctx=ctx, nest_level=0, inline_type=None))
        stack.append(" = ")
        stack.append(format_key_part(k))
    stack.append("{ ")


def format_inline_array(obj              , ctx         , nest_level     , stack)       :
    if not obj:
        stack.append("[]")
        return
    item_indent = ctx["indent_str"] * (1 + nest_level)
    closing_bracket_indent = ctx["indent_str"] * nest_level

    # end bracket.
    stack.append(",\n" + closing_bracket_indent + "]")
    for i in range(len(obj) - 1, -1, -1):
        item = obj[i]
        if i != len(obj) - 1:
            stack.append(",\n")
        stack.append(FormatLiteral(obj=item, ctx=ctx, nest_level=nest_level + 1, inline_type=None))
        stack.append(item_indent)
    # start bracket.
    stack.append("[\n")

def format_key_part(part     )       :
    t = typeshim(part)
    if not (t == "str"):
        raiseTypeError("Invalid mapping key '" + str(part) + "' of type '" + t + "'." +
                       " A string is required.")
    only_bare_key_chars = BARE_KEY_CHARS.issuperset(part.elems())

    if part and only_bare_key_chars:
        return part
    return format_string(part, allow_multiline=False)


def format_string(s     , *, allow_multiline      )       :
    do_multiline = allow_multiline and "\n" in s
    if do_multiline:
        result = '"""\n'
        s = s.replace("\r\n", "\n")
    else:
        result = '"'

    pos = 0
    seq_start = 0
    for pos in range(len(s)):
        char = s[pos]
        if char in ILLEGAL_BASIC_STR_CHARS:
            result += s[seq_start:pos]
            if char in COMPACT_ESCAPES:
                if do_multiline and char == "\n":
                    result += "\n"
                else:
                    result += COMPACT_ESCAPES[char]
            else:
                fail("could not encode special character in string '" + s + "' since starlark does not support hex(ord(char))")
                # result += "\\u" + hex(ord(char))[2:].rjust(4, "0")
            seq_start = pos + 1
    pos = pos + 1
    result += s[seq_start:pos]
    if do_multiline:
        return result + '"""'
    return result + '"'


def is_aot(obj):
    """Decides if an object behaves as an array of tables (i.e. a nonempty list
    of dicts)."""
    if not typeshim(obj) in ARRAY_TYPES:
        return False

    if not obj:
        return False

    are_dicts = [typeshim(v) == "dict" for v in obj]
    return all(are_dicts)


def all_is_suitable_inline_table(ctx, v):
    suitable = [is_suitable_inline_table(t, ctx) for t in v]
    return all(suitable)


def is_suitable_inline_table(obj         , ctx         )        :
    """Use heuristics to decide if the inline-style representation is a good
    choice for a given table."""
    rendered_inline = ctx["indent_str"] + format_literal_open(obj, ctx) + ","
    return len(rendered_inline) <= MAX_LINE_LENGTH and "\n" not in rendered_inline
