#!/usr/bin/env python3
"""Sanity-checks project.pbxproj without Xcode's `plutil -lint` (unavailable
on Linux): every 24-hex-char object id that's referenced somewhere in the
file is actually defined by an `isa = ...` object, and braces/parens stay
balanced throughout.
"""
import re
import sys

PATH = "ErdahlFamilyHub.xcodeproj/project.pbxproj"


def main() -> int:
    text = open(PATH, encoding="utf-8").read()

    braces = parens = 0
    for ch in text:
        if ch == "{":
            braces += 1
        elif ch == "}":
            braces -= 1
        elif ch == "(":
            parens += 1
        elif ch == ")":
            parens -= 1
    ok = True
    if braces != 0:
        print(f"FAIL: unbalanced braces, delta={braces}")
        ok = False
    if parens != 0:
        print(f"FAIL: unbalanced parens, delta={parens}")
        ok = False

    all_ids = set(re.findall(r"\b([0-9A-F]{24})\b", text))

    defined_ids = set(re.findall(r"\b([0-9A-F]{24})\b(?= /\* [^*]* \*/ = \{)", text))
    defined_ids |= set(re.findall(r"^\s*([0-9A-F]{24}) = \{", text, re.MULTILINE))

    referenced_ids = all_ids
    undefined = sorted(referenced_ids - defined_ids)
    if undefined:
        print(f"FAIL: {len(undefined)} id(s) referenced but never defined:")
        for i in undefined:
            print(f"  {i}")
        ok = False

    print(f"Total distinct object ids seen: {len(all_ids)}")
    print(f"Defined objects: {len(defined_ids)}")
    print(f"Brace balance: {braces}, paren balance: {parens}")

    if ok:
        print("OK: braces/parens balanced, all referenced ids are defined.")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
