# Stub Assets

This folder documents files you should create privately outside public version control.

## Suggested Private Structure

```text
private/
  gnome-extensions/
  remmina/
  vm/
    domains/
    usb/
  ssh/
```

## Notes

- Keep this public repo free of host-specific identifiers, IPs, and keys.
- For passthrough guests, define domain XML and USB mappings privately and reference them from local-only modules.
- For tunnels, keep identity files and remote endpoints in private modules or secret managers.
