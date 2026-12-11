#!/usr/bin/env python3
"""Check a YAML settings file against a JSON schema (written as YAML or JSON).

    validate_yaml.py config/settings.yml config/settings_schema.json

Prints SUCCESS and exits 0, or lists every problem (setting: message) and exits 1. It checks
what the schema says, so a setting the schema doesn't list is not reported.
"""
import os
import sys

import yaml
from jsonschema import Draft7Validator


def load(path):
    with open(path) as f:
        return yaml.load(f, Loader=yaml.SafeLoader)


def main():
    if len(sys.argv) != 3:
        print("Usage: ./validate_yaml.py <path_to_yaml_config> <path_to_json_schema>")
        return 1
    config_file, schema_file = sys.argv[1], sys.argv[2]
    for what, path in (('YAML config', config_file), ('JSON schema', schema_file)):
        if not os.path.exists(path):
            print("ERROR: %s '%s' not found or inaccessible" % (what, path))
            return 1
    config = load(config_file)
    errors = sorted(Draft7Validator(load(schema_file)).iter_errors(config), key=str)
    if not errors:
        print("SUCCESS: The configuration %s conforms to the expected schema!" % config_file)
        return 0
    print("ERROR: The configuration %s does not conform to the expected schema - see below for errors..." % config_file)
    for error in errors:
        print("  - %s: %s" % (error.path[0], error.message) if error.path else "  - %s" % error.message)
    return 1


if __name__ == '__main__':
    sys.exit(main())
