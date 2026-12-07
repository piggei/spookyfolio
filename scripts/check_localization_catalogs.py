#!/usr/bin/env python3
"""Check Spookyfolio ARB catalogs without Flutter or third-party packages.

Checks UTF-8/JSON, duplicate keys (including metadata), the expected locales,
message-key parity, nonempty translations, typed English placeholders and ICU
substitution/plural/select syntax. Placeholder comparisons use sets, so a
translation may repeat a placeholder or use it in additional plural branches.

This is a catalog preflight, not a replacement for `flutter gen-l10n`, the Dart
analyzer or widget tests. Run those gates with the project's qualified SDK too.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

LOCALES = ("en", "it", "ca", "de", "es", "fr", "ja", "ko", "nl", "pl", "pt", "tr", "uk", "zh")
PLURAL_CATEGORIES = {"zero", "one", "two", "few", "many", "other"}
NUMERIC_TYPES = {"int", "double", "num"}
IDENTIFIER = re.compile(r"[A-Za-z_][A-Za-z_0-9]*")


class CatalogError(ValueError):
    pass


def unique_object(pairs: list[tuple[str, object]]) -> dict[str, object]:
    result: dict[str, object] = {}
    for key, value in pairs:
        if key in result:
            raise CatalogError(f"duplicate JSON key {key!r}")
        result[key] = value
    return result


def reject_constant(value: str) -> None:
    raise CatalogError(f"non-JSON numeric constant {value}")


@dataclass
class MessageSyntax:
    names: set[str] = field(default_factory=set)
    choices: list[tuple[str, str, set[str]]] = field(default_factory=list)
    literals: list[str] = field(default_factory=list)

    def argument_names(self, kind: str) -> set[str]:
        return {name for name, actual, _ in self.choices if actual == kind}


class IcuParser:
    """Parse the substitutions, plural and select constructs used by gen_l10n.

    Inline number/date formatting is deliberately rejected: this project uses
    typed ARB placeholder metadata for formatting. Apostrophe escaping follows
    the project's use-escaping option; ordinary apostrophes remain text when
    that option is absent or false.
    """

    def __init__(self, value: str, *, escaping: bool = False) -> None:
        self.value = value
        self.index = 0
        self.escaping = escaping
        self.result = MessageSyntax()

    def fail(self, reason: str) -> None:
        raise CatalogError(f"ICU character {self.index + 1}: {reason}")

    def space(self) -> None:
        while self.index < len(self.value) and self.value[self.index].isspace():
            self.index += 1

    def expect(self, char: str) -> None:
        self.space()
        if not self.value.startswith(char, self.index):
            self.fail(f"expected {char!r}")
        self.index += len(char)

    def identifier(self) -> str:
        self.space()
        match = IDENTIFIER.match(self.value, self.index)
        if match is None:
            self.fail("expected a placeholder name or ICU argument type")
        self.index = match.end()
        return match.group()

    def quoted(self) -> None:
        self.index += 1
        while self.index < len(self.value):
            if self.value[self.index] == "'":
                self.index += 1
                if self.index < len(self.value) and self.value[self.index] == "'":
                    self.result.literals.append("'")
                    self.index += 1
                    continue
                return
            self.result.literals.append(self.value[self.index])
            self.index += 1
        self.fail("unclosed escaped literal")

    def message(self, *, nested: bool = False) -> None:
        while self.index < len(self.value):
            char = self.value[self.index]
            if char == "}":
                if not nested:
                    self.fail("unmatched closing brace")
                self.index += 1
                return
            if char == "{":
                self.argument()
            elif self.escaping and char == "'":
                if self.value.startswith("''", self.index):
                    self.result.literals.append("'")
                    self.index += 2
                else:
                    self.quoted()
            else:
                self.result.literals.append(char)
                self.index += 1
        if nested:
            self.fail("unclosed message or plural/select branch")

    def argument(self) -> None:
        self.expect("{")
        name = self.identifier()
        self.result.names.add(name)
        self.space()
        if self.value.startswith("}", self.index):
            self.index += 1
            return
        self.expect(",")
        kind = self.identifier()
        if kind not in {"plural", "select"}:
            self.fail(f"unsupported ICU argument type {kind!r}")
        self.expect(",")
        self.space()
        # Offset is part of ICU plural syntax, never a placeholder or literal.
        if kind == "plural" and self.value.startswith("offset:", self.index):
            self.index += len("offset:")
            self.space()
            offset = re.match(r"\d+", self.value[self.index :])
            if offset is None:
                self.fail("plural offset must be a nonnegative integer")
            self.index += offset.end()
        selectors: set[str] = set()
        while True:
            self.space()
            if self.index >= len(self.value):
                self.fail("unclosed plural/select argument")
            if self.value[self.index] == "}":
                self.index += 1
                break
            if kind == "plural":
                match = re.match(r"(?:=-?\d+(?:\.\d+)?|[A-Za-z]+)", self.value[self.index :])
            else:
                match = re.match(r"[^\s{},]+", self.value[self.index :])
            if match is None:
                self.fail("expected a plural/select branch selector")
            selector = match.group()
            self.index += match.end()
            if kind == "plural" and not selector.startswith("=") and selector not in PLURAL_CATEGORIES:
                self.fail(f"unknown plural category {selector!r}")
            if selector in selectors:
                self.fail(f"duplicate branch selector {selector!r}")
            selectors.add(selector)
            self.expect("{")
            self.message(nested=True)
        if "other" not in selectors:
            self.fail(f"{kind} requires an 'other' branch")
        self.result.choices.append((name, kind, selectors))

    def parse(self) -> MessageSyntax:
        self.message()
        return self.result


def escaping_option(config: Path) -> bool:
    if not config.exists():
        return False
    matches = re.findall(r"^\s*use-escaping\s*:\s*([^#\n]+)", config.read_text(encoding="utf-8"), re.MULTILINE)
    if len(matches) > 1:
        raise CatalogError("duplicate use-escaping option in l10n.yaml")
    if not matches:
        return False
    value = matches[0].strip().lower()
    if value not in {"true", "false"}:
        raise CatalogError("use-escaping must be true or false in l10n.yaml")
    return value == "true"


def placeholder_metadata(catalog: dict, key: str) -> dict:
    metadata = catalog.get("@" + key, {})
    if not isinstance(metadata, dict):
        raise CatalogError("message metadata must be an object")
    placeholders = metadata.get("placeholders", {})
    if not isinstance(placeholders, dict):
        raise CatalogError("placeholder metadata must be an object")
    for name, specification in placeholders.items():
        if not isinstance(specification, dict):
            raise CatalogError(f"placeholder {name!r} metadata must be an object")
    return placeholders


def numeric_literals(syntax: MessageSyntax) -> set[str]:
    # Multi-digit constants catch limits such as 2000 and 0100 without treating
    # the literal '1' in a singular branch as mandatory in every language.
    return set(re.findall(r"(?<!\d)\d{2,}(?!\d)", "".join(syntax.literals)))


def check(arb_dir: Path, config: Path, *, check_numbers: bool) -> int:
    errors: list[str] = []
    catalogs: dict[str, dict] = {}
    parsed: dict[str, dict[str, MessageSyntax]] = {}
    try:
        escaping = escaping_option(config)
    except (OSError, UnicodeError, CatalogError) as error:
        print(f"ERROR {config}: {error}", file=sys.stderr)
        return 1
    expected_files = {f"app_{locale}.arb" for locale in LOCALES}
    actual_files = {path.name for path in arb_dir.glob("app_*.arb")}
    for name in sorted(expected_files - actual_files):
        errors.append(f"missing catalog: {name}")
    for name in sorted(actual_files - expected_files):
        errors.append(f"unexpected catalog: {name}")
    for locale in LOCALES:
        path = arb_dir / f"app_{locale}.arb"
        if not path.exists():
            continue
        try:
            catalog = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_object, parse_constant=reject_constant)
            if not isinstance(catalog, dict):
                raise CatalogError("catalog root must be a JSON object")
            if catalog.get("@@locale") != locale:
                raise CatalogError(f"@@locale must be {locale!r}")
        except (OSError, UnicodeError, ValueError) as error:
            errors.append(f"{path.name}: {error}")
            continue
        catalogs[locale] = catalog
        parsed[locale] = {}
        for key, value in catalog.items():
            if key.startswith("@@"):
                continue
            if key.startswith("@"):
                if key[1:] not in catalog:
                    errors.append(f"{path.name}:{key}: metadata has no message")
                continue
            if not isinstance(value, str) or not value.strip():
                errors.append(f"{path.name}:{key}: message must be a nonempty string")
                continue
            try:
                parsed[locale][key] = IcuParser(value, escaping=escaping).parse()
                placeholder_metadata(catalog, key)
            except CatalogError as error:
                errors.append(f"{path.name}:{key}: {error}")
    english = catalogs.get("en")
    english_syntax = parsed.get("en", {})
    if english is not None:
        source_keys = {key for key in english if not key.startswith("@")}
        source_types: dict[str, dict[str, str]] = {}
        for key, syntax in english_syntax.items():
            try:
                metadata = placeholder_metadata(english, key)
            except CatalogError:
                continue  # Reported while parsing the file.
            if set(metadata) != syntax.names:
                errors.append(f"app_en.arb:{key}: placeholder metadata differs from ICU names; metadata={sorted(metadata)}, ICU={sorted(syntax.names)}")
            types = {}
            for name, spec in metadata.items():
                value = spec.get("type")
                if not isinstance(value, str) or not value.strip():
                    errors.append(f"app_en.arb:{key}: placeholder {name!r} needs an explicit type")
                else:
                    types[name] = value
            source_types[key] = types
        for locale, catalog in catalogs.items():
            keys = {key for key in catalog if not key.startswith("@")}
            if keys != source_keys:
                errors.append(f"app_{locale}.arb: message keys differ; missing={sorted(source_keys - keys)}, extra={sorted(keys - source_keys)}")
            for key, syntax in parsed[locale].items():
                source = english_syntax.get(key)
                if source is None:
                    continue
                if syntax.names != source.names:
                    errors.append(f"app_{locale}.arb:{key}: placeholders differ; missing={sorted(source.names - syntax.names)}, extra={sorted(syntax.names - source.names)}")
                types = source_types.get(key, {})
                for name, kind, selectors in syntax.choices:
                    expected_type = "numeric" if kind == "plural" else "String"
                    compatible = types.get(name) in NUMERIC_TYPES if kind == "plural" else types.get(name) == "String"
                    if not compatible:
                        errors.append(f"app_{locale}.arb:{key}: {kind} placeholder {name!r} must have {expected_type} type in English")
                    if locale in {"pl", "uk"} and kind == "plural":
                        required = {"one", "few", "many", "other"}
                        if not required <= selectors:
                            errors.append(f"app_{locale}.arb:{key}: cardinal plural {name!r} lacks categories {sorted(required - selectors)}")
                # CJK and Turkish may express a count with a simple placeholder
                # instead of an ICU plural. Selection by a nonnumeric token still
                # carries distinct meanings and must remain a select expression.
                required_kinds = ("plural", "select") if locale in {"pl", "uk"} else ("select",)
                for kind in required_kinds:
                    missing = source.argument_names(kind) - syntax.argument_names(kind)
                    if missing:
                        errors.append(f"app_{locale}.arb:{key}: lost {kind} argument(s) {sorted(missing)}")
                if locale != "en":
                    try:
                        metadata = placeholder_metadata(catalog, key)
                    except CatalogError:
                        continue
                    if metadata and set(metadata) != source.names:
                        errors.append(f"app_{locale}.arb:{key}: local placeholder metadata does not match English")
                    for name, spec in metadata.items():
                        if "type" in spec and spec["type"] != types.get(name):
                            errors.append(f"app_{locale}.arb:{key}: placeholder {name!r} type differs from English")
                if check_numbers:
                    missing_numbers = numeric_literals(source) - numeric_literals(syntax)
                    if missing_numbers:
                        errors.append(f"app_{locale}.arb:{key}: missing English numeric literal(s) {sorted(missing_numbers)}")
    if errors:
        for error in errors:
            print(f"ERROR {error}", file=sys.stderr)
        print(f"FAILED: {len(errors)} catalog issue(s).", file=sys.stderr)
        return 1
    total = sum(len(messages) for messages in parsed.values())
    for locale in LOCALES:
        messages = parsed[locale]
        parameters = sum(bool(message.names) for message in messages.values())
        plurals = sum(len(message.argument_names("plural")) for message in messages.values())
        print(f"OK {locale}: {len(messages)} messages, {parameters} parameterized, {plurals} plural messages")
    print(f"PASS: {len(catalogs)} locales, {total} translated messages; keys, JSON, ICU and typed placeholders consistent.")
    if check_numbers:
        print("PASS: English multi-digit numeric literals preserved across locales.")
    print("Flutter generation, analysis and widget tests remain separate validation gates.")
    return 0


def main() -> int:
    project = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--arb-dir", type=Path, default=project / "lib/l10n")
    parser.add_argument("--l10n-config", type=Path, default=project / "l10n.yaml")
    parser.add_argument("--check-numeric-literals", action="store_true", help="also require multi-digit constants, such as limits and years, to match English")
    args = parser.parse_args()
    return check(args.arb_dir, args.l10n_config, check_numbers=args.check_numeric_literals)


if __name__ == "__main__":
    raise SystemExit(main())
