"""Runs one search plugin and reports in JSON lines.

    search_runner.py info PLUGIN.py
    search_runner.py search PLUGIN.py CATEGORY WORDS
    search_runner.py download PLUGIN.py LINK
"""
import importlib.util
import json
import os
import sys
import urllib.parse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import helpers  # noqa: E402


def load(path):
    """Plugins are a file with a class of the same name in it."""
    name = os.path.splitext(os.path.basename(path))[0]
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return getattr(module, name)


def main(command, path, *rest):
    helpers.use_proxy_from_environment()
    engine = load(path)
    if command == "info":
        categories = getattr(engine, "supported_categories", {"all": ""})
        print(json.dumps({"name": str(getattr(engine, "name", "")), "url": str(getattr(engine, "url", "")),
                          "categories": [str(key) for key in categories]}))
    elif command == "search":
        category, words = rest
        plugin = engine()
        if category != "all" and category not in getattr(engine, "supported_categories", {}):
            return
        plugin.search(urllib.parse.quote(words), category)
    elif command == "download":
        plugin = engine()
        if hasattr(plugin, "download_torrent"):
            plugin.download_torrent(rest[0])   # prints "path address" itself
        else:
            print(helpers.download_file(rest[0]))


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
        sys.stdout.flush()
    except Exception as error:  # a plugin can fail in any way
        print(f"{type(error).__name__}: {error}", file=sys.stderr)
        sys.exit(1)
