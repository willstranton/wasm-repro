# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2021 Taneli Hukkinen
# Licensed to PSF under a Contributor Agreement.

def match_to_string_datetime(parts, raw_string):
    return raw_string

def match_to_string_localtime(parts, raw_string):
    return raw_string


def match_to_number(match, parse_float            )       :
    if match.group("floatpart"):
        return parse_float(match.group())
    return int(match.group(), 0)

DIGIT_CHARS = set(["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"])
NONZERO_DIGIT_CHARS = set(["1", "2", "3", "4", "5", "6", "7", "8", "9"])
def matches_time(s, pos):
    parts = {}
    # Check that there is minimum length to match a time (00:32:00)
    if pos + 8 > len(s):
        return False, -1, parts

    # ([01][0-9]|2[0-3])
    # Hours can be 00-19 or 20-23
    hour_tens = s[pos:pos+1]
    hour_ones = s[pos+1:pos+2]
    if not(
            ((hour_tens == "0" or hour_tens == "1") and hour_ones in DIGIT_CHARS) or
            (hour_tens == "2" and hour_ones in set(["0", "1", "2", "3"]))
    ):
        return False, -1, parts
    parts["hour"] = s[pos:pos+2]
    pos += 2

    # Hour and minute separator.
    if s[pos:pos+1] != ":":
        return False, -1, parts
    pos += 1

    # ([0-5][0-9])
    # Minutes can be 00-59
    min_tens = s[pos:pos+1]
    min_ones = s[pos+1:pos+2]
    if not(
            (min_tens in set(["0", "1", "2", "3", "4", "5"])) and
            (min_ones in DIGIT_CHARS)
    ):
        return False, -1, parts
    parts["minute"] = s[pos:pos+2]
    pos += 2
    
    # Minute and second separator.
    if s[pos:pos+1] != ":":
        return False, -1, parts
    pos += 1

    # ([0-5][0-9])
    # Seconds can be 00-59
    sec_tens = s[pos:pos+1]
    sec_ones = s[pos+1:pos+2]
    if not(
            (sec_tens in set(["0", "1", "2", "3", "4", "5"])) and
            (sec_ones in DIGIT_CHARS)
    ):
        return False, -1, parts
    parts["sec"] = s[pos:pos+2]
    pos += 2

    # Check we haven't reached end of string or can't support 2 more characters for a fractional second.
    if len(s) == pos or len(s) < pos + 2:
        return True, pos, parts

    # (?:\.([0-9]{1,6})[0-9]*)?    
    # Optional fractional seconds separator.
    # Must be a dot followed by a number.
    if not(
            s[pos:pos+1] == "." and s[pos+1:pos+2] in DIGIT_CHARS
    ):
        return True, pos, parts
    # skip over the dot.
    pos += 1

    # keep track of the fractional digits to capture.
    start_fractional = pos
    count_digits = 0

    # Any number of fractional seconds.
    for p in range(pos, len(s)):
        if s[p].isdigit():
            pos += 1
            count_digits += 1
            # only keep track of up to 6 digits.
            if count_digits <= 6:
                parts["micros"] = s[start_fractional:pos]
        else:
            break
                        
    return True, pos, parts
    
# ([0-9]{{4}})-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])
def matches_date(s, pos):
    parts = {}
    # Check that there is minimum length to match a date (1988-10-27).
    if pos + 10 > len(s):
        return False, -1, parts

    # ([0-9]{{4}})
    # Year can be 0000-9999.
    for p in range(pos, pos+4):
        if not s[p].isdigit():
            return False, -1, parts
    parts["year"] = s[pos:pos+4]
    pos += 4

    # Year and month separator.
    if s[pos:pos+1] != "-":
        return False, -1, parts
    pos += 1

    # (0[1-9]|1[0-2])
    # Month can be 01-12
    mon_tens = s[pos:pos+1]
    mon_ones = s[pos+1:pos+2]
    if not(
            (mon_tens == "0" and mon_ones in NONZERO_DIGIT_CHARS) or
            (mon_tens == "1" and mon_ones in set(["0", "1", "2"]))
    ):
        return False, -1, parts
    parts["month"] = s[pos:pos+2]
    pos += 2

    # Month and day separator.
    if s[pos:pos+1] != "-":
        return False, -1, parts
    pos += 1

    # (0[1-9]|[12][0-9]|3[01])
    # Day can be 01-31
    day_tens = s[pos:pos+1]
    day_ones = s[pos+1:pos+2]
    if not(
            (day_tens == "0" and day_ones in NONZERO_DIGIT_CHARS) or
            (day_tens in set(["1", "2"]) and day_ones in DIGIT_CHARS) or
            (day_tens == "3" and day_ones in set(["0", "1"]))
    ):
        return False, -1, parts
    parts["day"] = s[pos:pos+2]
    pos += 2

    return True, pos, parts

def matches_datetime(s, pos):
    matches, pos, date_parts = matches_date(s,pos)
    if not matches:
        return False, -1, date_parts

    # Time is optional.
    # Save the valid date position.
    date_pos = pos
    
    # Check that we can fit the date-time separator.
    if len(s) == pos or len(s) < pos + 1:
        return True, date_pos, date_parts
    # [Tt ]
    # Date and time separator
    if s[pos:pos+1] not in set(["T", "t", " "]):
        return True, date_pos, date_parts
    pos += 1

    matches, pos, time_parts = matches_time(s, pos)
    if not matches:
         # Partial time_parts are NOT returned.
        return True, date_pos, date_parts

    # Check that we haven't reached the end or that we have enough space for a time offset (min is one more character).
    if len(s) == pos or len(s) < pos + 1:
        return True, pos, date_parts | time_parts

    # Save the valid DateTime position before trying to parse the time offset.
    time_pos = pos

    # (?:([Zz])|([+-])([01][0-9]|2[0-3]):([0-5][0-9]))?
    # Optional time offset.
    offset_parts = {}
    
    # ([Zz])
    # Try the UTC offset
    if s[pos] in set(["Z", "z"]):
        offset_parts["zulu"] = s[pos]
        return True, pos + 1, date_parts | time_parts | offset_parts

    # Otherwise, it's the timezone offset.
    # Check that we haven't reached the end and can support the time offset size.
    if len(s) == pos or len(s) < pos + 6:
        return True, time_pos, date_parts | time_parts | offset_parts

    # ([+-])
    # Positive or negative offset
    if not s[pos] in set(["+", "-"]):
        return True, time_pos, date_parts | time_parts | offset_parts
    offset_sign = s[pos]
    pos += 1

    # ([01][0-9]|2[0-3])
    # Hours can be 00-23
    hour_tens = s[pos:pos+1]
    hour_ones = s[pos+1:pos+2]
    if not(
            ((hour_tens == "0" or hour_tens == "1") and hour_ones in DIGIT_CHARS) or
            (hour_tens == "2" and hour_ones in set(["0", "1", "2", "3"]))
    ):
        return True, time_pos, date_parts | time_parts | offset_parts
    offset_hour = s[pos:pos+2]
    pos += 2

    # Hour and minutes separator
    if s[pos:pos+1] != ":":
        return True, time_pos, date_parts | time_parts | offset_parts
    pos += 1

    # ([0-5][0-9])
    # Minutes can be 00-59
    min_tens = s[pos:pos+1]
    min_ones = s[pos+1:pos+2]
    if not(
            (min_tens in set(["0", "1", "2", "3", "4", "5"])) and
            (min_ones in DIGIT_CHARS)
    ):
        return True, time_pos, date_parts | time_parts | offset_parts
    offset_minute = s[pos:pos+2]
    pos += 2

    offset_parts["offset_sign"] = offset_sign
    offset_parts["offset_hour"] = offset_hour
    offset_parts["offset_minute"] = offset_minute
                 
    return True, pos, date_parts | time_parts | offset_parts

HEXDIGIT_CHARS        = set(['a', 'b', 'c', 'd', 'e', 'f', 'A', 'B', 'C', 'D', 'E', 'F', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9'])

def matches_hex(s, pos):
    # Check that there is minimum length to match a hex number.
    if pos + 3 > len(s):
        return False, -1

    #  0x[0-9A-Fa-f](?:_?[0-9A-Fa-f])*   # hex
    if not (s[pos:pos+2] == "0x"):
        return False, -1
    pos += 2

    if not (s[pos] in HEXDIGIT_CHARS):
        return False, -1
    pos += 1

    # (?:_?[0-9A-Fa-f])*
    # Any number of hex characters with optional underscores.
    for p in range(pos, len(s)):
        # Reached end of string yet?
        if len(s) == pos:
            return True, pos

        if s[pos] == "_":
            # Check that there's space for another hex digit.
            if not len(s) > pos+1:
                return True, pos
            if not s[pos+1] in HEXDIGIT_CHARS:
                return True, pos
            pos += 2
        elif s[pos] in HEXDIGIT_CHARS:
            pos += 1
        else:  # Not a valid hex digit.
            return True, pos

    return True, pos

def matches_bin(s, pos):
    # Check that there is minimum length to match a bin number.
    if pos + 3 > len(s):
        return False, -1

    #     0b[01](?:_?[01])*                 # bin
    if not (s[pos:pos+2] == "0b"):
        return False, -1
    pos += 2

    if not (s[pos] in set(["0", "1"])):
        return False, -1
    pos += 1

    # (?:_?[01])*
    # Any number of bin characters with optional underscores.
    for p in range(pos, len(s)):
        # Reached end of string yet?
        if len(s) == pos:
            return True, pos

        if s[pos] == "_":
            # Check that there's space for another bin digit.
            if not len(s) > pos+1:
                return True, pos
            if not s[pos+1] in set(["0", "1"]):
                return True, pos
            pos += 2
        elif s[pos] in set(["0", "1"]):
            pos += 1
        else:  # Not a valid bin digit.
            return True, pos

    return True, pos

OCTALDIGIT_CHARS        = set(['0', '1', '2', '3', '4', '5', '6', '7'])

def matches_oct(s, pos):
    # 0o[0-7](?:_?[0-7])*
    # Check that there is minimum length to match an oct number.
    if pos + 3 > len(s):
        return False, -1
    #     0o[0-7](?:_?[0-7])*
    if not (s[pos:pos+2] == "0o"):
        return False, -1
    pos += 2

    if not (s[pos] in OCTALDIGIT_CHARS):
        return False, -1
    pos += 1

    # (?:_?[0-7])*
    # Any number of oct characters with optional underscores.
    for p in range(pos, len(s)):
        # Reached end of string yet?
        if len(s) == pos:
            return True, pos

        if s[pos] == "_":
            # Check that there's space for another oct digit.
            if not len(s) > pos+1:
                return True, pos
            if not s[pos+1] in OCTALDIGIT_CHARS:
                return True, pos
            pos += 2
        elif s[pos] in OCTALDIGIT_CHARS:
            pos += 1
        else:  # Not a valid oct digit.
            return True, pos

    return True, pos

def matches_dec(s, pos):
    parts = {}
    int_matches, int_match_end = matches_int(s, pos)
    if not int_matches:
        return False, -1, parts
    pos = int_match_end
    start_floatpart = int_match_end
    
    # optional fractional part
    frac_matches, frac_match_end = matches_fractional(s, int_match_end)

    exp_match_start = int_match_end
    if frac_matches:
        exp_match_start = frac_match_end
        pos = frac_match_end

    # optional exponent part
    exp_matches, exp_match_end = matches_exponent(s, exp_match_start)
    if exp_matches:
        pos = exp_match_end

    if pos != start_floatpart:
        parts["floatpart"] = s[start_floatpart:pos]
    return True, pos, parts

def matches_int(s, pos):
    if len(s) == pos:
        return False, -1

    # [+-]?
    # Optional sign.
    if s[pos] == "+" or s[pos] == "-":
        pos += 1
        if len(s) == pos:
            return False, -1

    # (?:0|[1-9](?:_?[0-9])*)
    if s[pos] == "0":
        return True, pos + 1

    if not s[pos] in NONZERO_DIGIT_CHARS:
        return False, -1
    pos += 1

    # (?:_?[0-9])*
    # Any number of dec characters with optional underscores.
    for p in range(pos, len(s)):
        # Reached end of string yet?
        if len(s) == pos:
            return True, pos

        if s[pos] == "_":
            # Check that there's space for another digit.
            if not len(s) > pos+1:
                return True, pos
            if not s[pos+1] in DIGIT_CHARS:
                return True, pos
            pos += 2
        elif s[pos] in DIGIT_CHARS:
            pos += 1
        else:
            break

    return True, pos

def matches_fractional(s, pos):
    # (?:\.[0-9](?:_?[0-9])*)?

    # Check that there is minimum length to match a fractional part
    # A dot followed by a number
    if pos + 2 > len(s):
        return False, -1

    if not (s[pos] == "." and s[pos+1] in DIGIT_CHARS):
        return False, -1
    pos += 2

    # Any number of digits with optional underscores.
    for p in range(pos, len(s)):
        # Reached end of string yet?
        if len(s) == pos:
            return True, pos

        if s[pos] == "_":
            # Check that there's space for another digit.
            if not len(s) > pos+1:
                return True, pos
            if not s[pos+1] in DIGIT_CHARS:
                return True, pos
            pos += 2
        elif s[pos] in DIGIT_CHARS:
            pos += 1
        else:  # Not a valid digit.
            break

    return True, pos
    

def matches_exponent(s, pos):
    # (?:[eE][+-]?[0-9](?:_?[0-9])*)?
    # Check that there is minimum length to match a exponential part
    # An "e" followed by a number
    if pos + 2 > len(s):
        return False, -1

    if not (s[pos] == "e" or s[pos] == "E"):
        return False, -1
    pos += 1

    # Optional sign.
    if s[pos] == "+" or s[pos] == "-":
        pos += 1
        # Check that we didn't reach the end of string.
        if pos == len(s):
            return False, -1

    if not s[pos] in DIGIT_CHARS:
        return False, -1
    pos += 1

    # Any number of digits with optional underscores.
    for p in range(pos, len(s)):
        # Reached end of string yet?
        if len(s) == pos:
            return True, pos

        if s[pos] == "_":
            # Check that there's space for another digit.
            if not len(s) > pos+1:
                return True, pos
            if not s[pos+1] in DIGIT_CHARS:
                return True, pos
            pos += 2
        elif s[pos] in DIGIT_CHARS:
            pos += 1
        else:  # Not a valid digit.
            break

    return True, pos
    
def matches_number(s, pos):
    matches, p = matches_hex(s, pos)
    if matches:
        return True, p, {}

    matches, p = matches_bin(s, pos)
    if matches:
        return True, p, {}

    matches, p = matches_oct(s, pos)
    if matches:
        return True, p, {}

    matches, p, parts = matches_dec(s, pos)
    if matches:
        return True, p, parts

    return False, -1, {}
