# Changelog

## 1.0.1

- Add pins to portable container windows, including medical bags, weapon cases,
  secure containers, toolboxes and wallets.
- Restore windows inside the game's native inspector canvas so native dragging works.
- Read and write native canvas coordinates; ignore the default zero viewport slot
  returned for detached widgets.
- Restore saved positions before tracking moves and protect them from late native
  initial positioning during window creation.
- Preserve individual pins and positions per save, including nested carried containers.

## 1.0.0

- Initial backpack pin UI and per-save position storage.
- Automatically reopen pinned, carried backpacks when character inventory opens.

## Distribution

The GitHub-ready distribution keeps the tested 1.0.1 runtime unchanged. It provides
separate mod-only and fresh-install bundles, English and Ukrainian documentation,
MIT licensing and an offline, portable release packager.
