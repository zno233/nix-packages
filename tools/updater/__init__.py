"""Declarative update engine for this package collection.

Update recipes live next to what they update:

  packages/apps/<app>/update.toml
  packages/fonts/<vendor>/update.toml

An app without a recipe is updated by nix-update; a font vendor is only
touched when it has a recipe.  See tools/update --help for the command line.
"""
