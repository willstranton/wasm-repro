# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2021 Taneli Hukkinen
# Licensed to PSF under a Contributor Agreement.

load(":type_matchers.bzl",
     match_to_datetime = "match_to_string_datetime",
     match_to_localtime = "match_to_string_datetime",
     "match_to_number",
     "matches_datetime",
     "matches_time",
     "matches_number",
)

# ASCII_CTRL: Final = set([chr(i) for i in range(32)]) | set([chr(127)])
# Octal form:
ASCII_CTRL = set(['\0', '\1', '\2', '\3', '\4', '\5', '\6', '\7', '\10', '\11', '\12', '\13', '\14', '\15', '\16', '\17', '\20', '\21', '\22', '\23', '\24', '\25', '\26', '\27', '\30', '\31', '\32', '\33', '\34', '\35', '\36', '\37', '\177'])

# Neither of these sets include quotation mark or backslash. They are
# currently handled as separate cases in the parser functions.
ILLEGAL_BASIC_STR_CHARS        = ASCII_CTRL - set(["\t"])
ILLEGAL_MULTILINE_BASIC_STR_CHARS        = ASCII_CTRL - set(["\t", "\n"])

ILLEGAL_LITERAL_STR_CHARS        = ILLEGAL_BASIC_STR_CHARS
ILLEGAL_MULTILINE_LITERAL_STR_CHARS        = ILLEGAL_MULTILINE_BASIC_STR_CHARS

ILLEGAL_COMMENT_CHARS        = ILLEGAL_BASIC_STR_CHARS

TOML_WS        = set([" ", "\t"])
TOML_WS_AND_NEWLINE        = TOML_WS | set(["\n"])
BARE_KEY_CHARS        = set(
    ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm', 'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z', 'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '-', '_']
)
KEY_INITIAL_CHARS        = BARE_KEY_CHARS | set(["\"", "'"])
HEXDIGIT_CHARS        = set(['a', 'b', 'c', 'd', 'e', 'f', 'A', 'B', 'C', 'D', 'E', 'F', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9'])

BASIC_STR_ESCAPE_REPLACEMENTS        = {
        "\\b": "\b",  # backspace
        "\\t": "\t",  # tab
        "\\n": "\n",  # linefeed
        "\\f": "\f",  # form feed
        "\\r": "\r",  # carriage return
        '\\"': "\"",  # quote
        "\\\\": "\\",  # backslash
    }

MARKER = lambda: None

def raiseTypeError(msg):
    fail(msg)

def raiseKeyError(msg):
    fail(msg)

def raiseNotImplemented(msg):
    fail(msg)

def raiseValueError(msg):
    fail(msg)

def raiseTOMLDecodeError(msg, doc, pos):
    lineno = doc.count("\n", 0, pos) + 1
    if lineno == 1:
        colno = pos + 1
    else:
        colno = pos - doc.rindex("\n", 0, pos)

    if pos >= len(doc):
        coord_repr = "end of document"
    else:
        coord_repr = "line " + lineno + ", column " + colno
    errmsg = msg + " (at " + coord_repr + ")"
    fail(errmsg)

def loads(__s     , *, parse_float             = float)                  :  # noqa: C901
    """Parse TOML from a string."""

    t = str(type(__s))
    if not (t == "<class 'str'>" or t == "string"):
        raiseTypeError("Expected str object, not " + t)

    # The spec allows converting "\r\n" to "\n", even in string
    # literals. Let's do so to simplify parsing.
    src = __s.replace("\r\n", "\n")
    pos = 0
    out = Output_init()
    header      = ()
    parse_float = make_safe_parse_float(parse_float)

    # Parse one statement at a time
    # (typically means one line in TOML source)
    for _ in range(len(__s) + 1):  # originally a while True.
        # 1. Skip line leading whitespace
        pos = skip_chars(src, pos, TOML_WS)

        # 2. Parse rules. Expect one of the following:
        #    - end of file
        #    - end of line
        #    - comment
        #    - key/value pair
        #    - append dict to list (and move to its namespace)
        #    - create dict (and move to its namespace)
        # Skip trailing whitespace when applicable.
        if pos >= 0 and pos < len(src):
            char = src[pos]
        else:
            break
        if char == "\n":
            pos += 1
            continue
        if char in KEY_INITIAL_CHARS:
            pos = key_value_rule(src, pos, out, header, parse_float)
            pos = skip_chars(src, pos, TOML_WS)
        elif char == "[":
            if pos+1 >= 0 and pos+1 < len(src):
                second_char             = src[pos + 1]
            else:
                second_char = None
            Flags_finalize_pending(out["flags"])
            if second_char == "[":
                pos, header = create_list_rule(src, pos, out)
            else:
                pos, header = create_dict_rule(src, pos, out)
            pos = skip_chars(src, pos, TOML_WS)
        elif char != "#":
            raiseTOMLDecodeError("Invalid statement", src, pos)

        # 3. Skip comment
        pos = skip_comment(src, pos)

        # 4. Expect end of line or end of file
        if pos >= 0 and pos < len(src):
            char = src[pos]
        else:
            break
        if char != "\n":
            raiseTOMLDecodeError(
                "Expected newline or end of document after a statement", src, pos
            )
        pos += 1

    return out["data"]["dict"]

# Begin starlark "class" for Flags:
"""Flags that map to parsed keys/namespaces."""

# Marks an immutable namespace (inline array or inline table).
Flags_FROZEN = 0
# Marks a nest that has been explicitly created and can no longer
# be opened using the "[table]" syntax.
Flags_EXPLICIT_NEST = 1

def Flags_init():
    return {
        "_flags": {},
        "_pending_flags": set(),
    }

def Flags_add_pending(self, key, flag):
    self["_pending_flags"].add((key, flag))

def Flags_finalize_pending(self):
    for key, flag in self["_pending_flags"]:
        Flags_set(self, key, flag, recursive=False)
    self["_pending_flags"].clear()

def Flags_unset_all(self, key):
    cont = self["_flags"]
    for k in key[:-1]:
        if k not in cont:
            return
        cont = cont[k]["nested"]
    cont.pop(key[-1], None)

def Flags_set(self, key, flag, *, recursive      ):  # noqa: A003
    cont = self["_flags"]
    key_parent, key_stem = key[:-1], key[-1]
    for k in key_parent:
        if k not in cont:
            cont[k] = {"flags": set(), "recursive_flags": set(), "nested": {}}
        cont = cont[k]["nested"]
    if key_stem not in cont:
        cont[key_stem] = {"flags": set(), "recursive_flags": set(), "nested": {}}
    cont[key_stem]["recursive_flags" if recursive else "flags"].add(flag)

def Flags_is_(self, key, flag):
    if not key:
        return False  # document root has no flags
    cont = self["_flags"]
    for k in key[:-1]:
        if k not in cont:
            return False
        inner_cont = cont[k]
        if flag in inner_cont["recursive_flags"]:
            return True
        cont = inner_cont["nested"]
    key_stem = key[-1]
    if key_stem in cont:
        inner_cont = cont[key_stem]
        return flag in inner_cont["flags"] or flag in inner_cont["recursive_flags"]
    return False    


# Begin starlark "class" for NestedDict:
def NestedDict_init():
    return {
        # The parsed content of the TOML document
        "dict": {}
    }
def NestedDict_get_or_create_nest(
    self,
    key,
    *,
    access_lists = True,
):
    cont      = self["dict"]
    for k in key:
        if k not in cont:
            cont[k] = {}
        cont = cont[k]
        t = str(type(cont))
        if access_lists and (t == "<class 'list'>" or t == "list"):
            cont = cont[-1]
        t = str(type(cont))
        if not (t == "<class 'dict'>" or t == "dict"):
            raiseKeyError("There is no nest behind this key")
    return cont  # type: ignore[no-any-return]

def NestedDict_append_nest_to_list(self, key):
    cont = NestedDict_get_or_create_nest(self, key[:-1])
    last_key = key[-1]
    if last_key in cont:
        list_ = cont[last_key]
        t = str(type(list_))
        if not (t == "<class 'list'>" or t == "list"):
            raiseKeyError("An object other than list found behind this key")
        list_.append({})
    else:
        cont[last_key] = [{}]

def Output_init():
    return {
        "data": NestedDict_init(),
        "flags": Flags_init()
    }


def Stack(handler, values):
    """Dict to track arrays and tables."""
    return {
        "handler": handler,
        "values": values
    }

def Table(nested_dict, flags, key):
    return {
        "nested_dict": nested_dict,
        "flags": flags,
        "key": key
    }

def skip_chars(src     , pos     , chars               )       :
    for p in range(pos, len(src) + 1):
        if p == len(src):
            return p
        if src[p] not in chars:
            break
    return p

def skip_until(
    src     ,
    pos     ,
    expect     ,
    *,
    error_on                ,
    error_on_eof      ,
)       :
    new_pos = src.find(expect, pos)
    if new_pos == -1:
        new_pos = len(src)
        if error_on_eof:
            raiseTOMLDecodeError("Expected " + repr(expect), src, new_pos)

    if not error_on.isdisjoint(src[pos:new_pos].elems()):
        for p in range(pos, len(src)):
            if src[p] in error_on:
                raiseTOMLDecodeError("Found invalid character " + repr(src[p]), src, p)
    return new_pos


def skip_comment(src     , pos     )       :
    if pos >= 0 and pos < len(src):
        char             = src[pos]
    else:
        char = None
    if char == "#":
        return skip_until(
            src, pos + 1, "\n", error_on=ILLEGAL_COMMENT_CHARS, error_on_eof=False
        )
    return pos


def skip_comments_and_array_ws(src     , pos     )       :
    for _ in range(pos, len(src)+1): # originally a while True.
        pos_before_skip = pos
        pos = skip_chars(src, pos, TOML_WS_AND_NEWLINE)
        pos = skip_comment(src, pos)
        if pos == pos_before_skip:
            return pos


def create_dict_rule(src     , pos     , out        )                   :
    pos += 1  # Skip "["
    pos = skip_chars(src, pos, TOML_WS)
    pos, key = parse_key(src, pos)

    if Flags_is_(out["flags"], key, Flags_EXPLICIT_NEST) or Flags_is_(out["flags"], key, Flags_FROZEN):
        raiseTOMLDecodeError("Cannot declare " + str(key) + " twice", src, pos)
    Flags_set(out["flags"], key, Flags_EXPLICIT_NEST, recursive=False)
    NestedDict_get_or_create_nest(out["data"], key)

    if not src.startswith("]", pos):
        raiseTOMLDecodeError(
            "Expected ']' at the end of a table declaration", src, pos
        )
    return pos + 1, key


def create_list_rule(src     , pos     , out        )                   :
    pos += 2  # Skip "[["
    pos = skip_chars(src, pos, TOML_WS)
    pos, key = parse_key(src, pos)

    if Flags_is_(out["flags"], key, Flags_FROZEN):
        raiseTOMLDecodeError("Cannot mutate immutable namespace " + str(key), src, pos)
    # Free the namespace now that it points to another empty list item...
    Flags_unset_all(out["flags"], key)
    # ...but this key precisely is still prohibited from table declaration
    Flags_set(out["flags"], key, Flags_EXPLICIT_NEST, recursive=False)
    NestedDict_append_nest_to_list(out["data"], key)

    if not src.startswith("]]", pos):
        raiseTOMLDecodeError(
            "Expected ']]' at the end of an array declaration", src, pos
        )
    return pos + 2, key


def key_value_rule(
    src     , pos     , out        , header     , parse_float            
)       :
    stack              = []
    pos, key, value = parse_key_value_pair(src, pos, parse_float, stack)
    for _ in range(0, len(src)): # originally a while True. Can't have more stacks than characters.
        if len(stack) == 0:
            break
        pos, value = stack[-1]["handler"](
            src=src, pos=pos, parse_float=parse_float, value=value, stack=stack
        )

    key_parent, key_stem = key[:-1], key[-1]
    abs_key_parent = header + key_parent

    relative_path_cont_keys = [header + key[:i] for i in range(1, len(key))]
    for cont_key in relative_path_cont_keys:
        # Check that dotted key syntax does not redefine an existing table
        if Flags_is_(out["flags"], cont_key, Flags_EXPLICIT_NEST):
            raiseTOMLDecodeError("Cannot redefine namespace " + str(cont_key), src, pos)
        # Containers in the relative path can't be opened with the table syntax or
        # dotted key/value syntax in following table sections.
        Flags_add_pending(out["flags"], cont_key, Flags_EXPLICIT_NEST)

    if Flags_is_(out["flags"], abs_key_parent, Flags_FROZEN):
        raiseTOMLDecodeError(
            "Cannot mutate immutable namespace " + str(abs_key_parent), src, pos
        )

    nest = NestedDict_get_or_create_nest(out["data"], abs_key_parent)
    if key_stem in nest:
        raiseTOMLDecodeError("Cannot overwrite a value", src, pos)
    # Mark inline table and array namespaces recursively immutable
    t = str(type(value))
    if t == "<class 'dict'>" or t == "<class 'list'>" or t =="dict" or t == "list":
        Flags_set(out["flags"], header + key, Flags_FROZEN, recursive=True)
    nest[key_stem] = value
    return pos


def parse_key_value_pair(
    src     , pos     , parse_float            , stack             
)                        :
    pos, key = parse_key(src, pos)
    if pos >= 0 and pos < len(src):
        char             = src[pos]
    else:
        char = None
    if char != "=":
        raiseTOMLDecodeError("Expected '=' after a key in a key/value pair", src, pos)
    pos += 1
    pos = skip_chars(src, pos, TOML_WS)
    pos, value = parse_value(src, pos, parse_float, stack)
    return pos, key, value


def parse_key(src     , pos     )                   :
    pos, key_part = parse_key_part(src, pos)
    key      = (key_part,)
    pos = skip_chars(src, pos, TOML_WS)
    for _ in range(pos, len(src)+1): # originally a while True.
        if pos >= 0 and pos < len(src):
            char             = src[pos]
        else:
            char = None
        if char != ".":
            return pos, key
        pos += 1
        pos = skip_chars(src, pos, TOML_WS)
        pos, key_part = parse_key_part(src, pos)
        key += (key_part,)
        pos = skip_chars(src, pos, TOML_WS)


def parse_key_part(src     , pos     )                   :
    if pos >=0 and pos < len(src):
        char             = src[pos]
    else:
        char = None
    if char in BARE_KEY_CHARS:
        start_pos = pos
        pos = skip_chars(src, pos, BARE_KEY_CHARS)
        return pos, src[start_pos:pos]
    if char == "'":
        return parse_literal_str(src, pos)
    if char == '"':
        return parse_one_line_basic_str(src, pos)
    raiseTOMLDecodeError("Invalid initial character for a key part", src, pos)


def parse_one_line_basic_str(src     , pos     )                   :
    pos += 1
    return parse_basic_str(src, pos, multiline=False)


def open_array(
    src     , pos     , stack             
)                                   :
    pos += 1
    array            = []
    pos = skip_comments_and_array_ws(src, pos)
    if src.startswith("]", pos):
        return pos + 1, array
    stack.append(Stack(handler=parse_array, values=array))
    return pos, MARKER

def parse_array(
    src     , pos     , parse_float            , value     , stack             
)                                   :
    if value == MARKER:
        pos, value = parse_value(src, pos, parse_float, stack)
    if value == MARKER:
        return pos, MARKER
    stack[-1]["values"].append(value)
    pos = skip_comments_and_array_ws(src, pos)

    c = src[pos : pos + 1]
    if c == "]":
        return pos + 1, stack.pop()["values"]
    if c != ",":
        raiseTOMLDecodeError("Unclosed array", src, pos)
    pos += 1

    pos = skip_comments_and_array_ws(src, pos)
    if src.startswith("]", pos):
        return pos + 1, stack.pop()["values"]
    return pos, MARKER


def open_inline_table(
    src     , pos     , stack             
)                                             :
    pos += 1
    nested_dict = NestedDict_init()
    flags = Flags_init()

    pos = skip_chars(src, pos, TOML_WS)
    if src.startswith("}", pos):
        return pos + 1, nested_dict["dict"]

    stack.append(
        Stack(handler=parse_inline_table, values=Table(nested_dict, flags, None))
    )
    return pos, MARKER


def parse_inline_table(
    src     , pos     , parse_float            , value     , stack             
)                                 :
    table = stack[-1]["values"]
    nested_dict = table["nested_dict"]
    flags = table["flags"]
    key = table["key"]

    if value == MARKER:
        pos, key, value = parse_key_value_pair(src, pos, parse_float, stack)
        table["key"] = key
    if value == MARKER:
        return pos, MARKER
    key_parent, key_stem = key[:-1], key[-1]
    if Flags_is_(flags, key, Flags_FROZEN):
        raiseTOMLDecodeError("Cannot mutate immutable namespace " + repr(key) , src, pos)
    nest = NestedDict_get_or_create_nest(nested_dict, key_parent, access_lists=False)
    if key_stem in nest:
        raiseTOMLDecodeError("Duplicate inline table key " + key_stem, src, pos)
    nest[key_stem] = value
    pos = skip_chars(src, pos, TOML_WS)
    c = src[pos : pos + 1]
    if c == "}":
        stack.pop()
        return pos + 1, nested_dict["dict"]
    if c != ",":
        raiseTOMLDecodeError("Unclosed inline table", src, pos)
    t = str(type(value))
    if t == "<class 'dict'>" or t == "<class 'list'>" or t == "dict" or t == "list":
        Flags_set(flags, key, Flags_FROZEN, recursive=True)
    pos += 1
    pos = skip_chars(src, pos, TOML_WS)
    return pos, MARKER

def parse_basic_str_escape(
    src     , pos     , *, multiline       = False
)                   :
    escape_id = src[pos : pos + 2]
    pos += 2
    if multiline and escape_id in ["\\ ", "\\\t", "\\\n"]:
        # Skip whitespace until next non-whitespace character or end of
        # the doc. Error if non-whitespace is found before newline.
        if escape_id != "\\\n":
            pos = skip_chars(src, pos, TOML_WS)
            if pos >=0 and pos < len(src):
                char = src[pos]
            else:
                return pos, ""
            if char != "\n":
                raiseTOMLDecodeError("Unescaped '\\' in a string", src, pos)
            pos += 1
        pos = skip_chars(src, pos, TOML_WS_AND_NEWLINE)
        return pos, ""
    if escape_id == "\\u":
        raiseNotImplemented("LIMITATION: Unicode escape characters not implemented, pos: " + str(pos))
    if escape_id == "\\U":
        raiseNotImplemented("LIMITATION: Unicode escape characters not implemented, pos: " + str(pos))
    return pos, BASIC_STR_ESCAPE_REPLACEMENTS[escape_id]


def parse_basic_str_escape_multiline(src     , pos     )                   :
    return parse_basic_str_escape(src, pos, multiline=True)


# def parse_hex_char(src     , pos     , hex_len     )                   :
#     hex_str = src[pos : pos + hex_len]
#     if len(hex_str) != hex_len or not HEXDIGIT_CHARS.issuperset(hex_str):
#         raiseTOMLDecodeError("Invalid hex value", src, pos)
#     pos += hex_len
#     hex_int = int(hex_str, 16)
#     if not is_unicode_scalar_value(hex_int):
#         raiseTOMLDecodeError(
#             "Escaped character is not a Unicode scalar value", src, pos
#         )
#     return pos, chr(hex_int)


def parse_literal_str(src     , pos     )                   :
    pos += 1  # Skip starting apostrophe
    start_pos = pos
    pos = skip_until(
        src, pos, "'", error_on=ILLEGAL_LITERAL_STR_CHARS, error_on_eof=True
    )
    return pos + 1, src[start_pos:pos]  # Skip ending apostrophe


def parse_multiline_str(src     , pos     , *, literal      )                   :
    pos += 3
    if src.startswith("\n", pos):
        pos += 1

    if literal:
        delim = "'"
        end_pos = skip_until(
            src,
            pos,
            "'''",
            error_on=ILLEGAL_MULTILINE_LITERAL_STR_CHARS,
            error_on_eof=True,
        )
        result = src[pos:end_pos]
        pos = end_pos + 3
    else:
        delim = '"'
        pos, result = parse_basic_str(src, pos, multiline=True)

    # Add at maximum two extra apostrophes/quotes if the end sequence
    # is 4 or 5 chars long instead of just 3.
    if not src.startswith(delim, pos):
        return pos, result
    pos += 1
    if not src.startswith(delim, pos):
        return pos, result + delim
    pos += 1
    return pos, result + (delim * 2)


def parse_basic_str(src     , pos     , *, multiline      )                   :
    if multiline:
        error_on = ILLEGAL_MULTILINE_BASIC_STR_CHARS
        parse_escapes = parse_basic_str_escape_multiline
    else:
        error_on = ILLEGAL_BASIC_STR_CHARS
        parse_escapes = parse_basic_str_escape
    result = ""
    start_pos = pos
    for _ in range(pos, len(src)+1):  # originally while True:
        if pos >= 0 and pos < len(src):
            char = src[pos]
        else:
            raiseTOMLDecodeError("Unterminated string", src, pos)
        if char == '"':
            if not multiline:
                return pos + 1, result + src[start_pos:pos]
            if src.startswith('"""', pos):
                return pos + 3, result + src[start_pos:pos]
            pos += 1
            continue
        if char == "\\":
            result += src[start_pos:pos]
            pos, parsed_escape = parse_escapes(src, pos)
            result += parsed_escape
            start_pos = pos
            continue
        if char in error_on:
            raiseTOMLDecodeError("Illegal character " + repr(char), src, pos)
        pos += 1


def parse_value(  # noqa: C901
    src     , pos     , parse_float            , stack             
)                   :
    if pos >= 0 and pos < len(src):
        char             = src[pos]
    else:
        char = None

    # IMPORTANT: order conditions based on speed of checking and likelihood

    # Basic strings
    if char == '"':
        if src.startswith('"""', pos):
            return parse_multiline_str(src, pos, literal=False)
        return parse_one_line_basic_str(src, pos)

    # Literal strings
    if char == "'":
        if src.startswith("'''", pos):
            return parse_multiline_str(src, pos, literal=True)
        return parse_literal_str(src, pos)

    # Booleans
    if char == "t":
        if src.startswith("true", pos):
            return pos + 4, True
    if char == "f":
        if src.startswith("false", pos):
            return pos + 5, False

    # Arrays
    if char == "[":
        return open_array(src, pos, stack)

    # Inline tables
    if char == "{":
        return open_inline_table(src, pos, stack)

    # Dates and times
    dt_match, end, parts = matches_datetime(src, pos)
    if dt_match:
        datetime_obj = match_to_datetime(parts, src[pos:end])
        return end, datetime_obj
    t_match, end, parts = matches_time(src,pos)
    if t_match:
        return end, match_to_localtime(parts, src[pos:end])

    # Integers and "normal" floats.
    # The "regex" will greedily match any type starting with a decimal
    # char, so needs to be located after handling of dates and times.
    matches, end, parts = matches_number(src, pos)
    if matches:
        n = src[pos:end]
        if parts.get("floatpart", False):
            return end, parse_float(n)
        return end, int(n, 0)

    # Special floats
    first_three = src[pos : pos + 3]
    if first_three in ["inf", "nan"]:
        return pos + 3, parse_float(first_three)
    first_four = src[pos : pos + 4]
    if first_four in ["-inf", "+inf", "-nan", "+nan"]:
        return pos + 4, parse_float(first_four)

    raiseTOMLDecodeError("Invalid value", src, pos)


def is_unicode_scalar_value(codepoint     )        :
    return (0 <= codepoint and codepoint <= 55295) or (57344 <= codepoint and codepoint <= 1114111)


def make_safe_parse_float(parse_float            )              :
    """A decorator to make `parse_float` safe.

    `parse_float` must not return dicts or lists, because these types
    would be mixed with parsed TOML tables and arrays, thus confusing
    the parser. The returned decorated callable raises `ValueError`
    instead of returning illegal types.
    """
    # The default `float` callable never returns illegal types. Optimize it.
    if parse_float == float:
        return float

    def safe_parse_float(float_str     )       :
        float_value = parse_float(float_str)
        t = str(type(float_value))  # TODO change to what skylark would output.
        if (t == "dict" or t == "<class 'dict'>"  # I think skylark is just dict?  and python is the latter
            or t == "list" or t == "<class 'list'>"):
            raiseValueError("parse_float must not return dicts or lists")
        return float_value

    return safe_parse_float
