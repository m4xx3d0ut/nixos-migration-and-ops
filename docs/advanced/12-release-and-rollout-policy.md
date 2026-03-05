# Step 12 — Release + rollout policy (tag → stage → promote → rollback)

_Track: Advanced 13/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./11-policy-and-guard-rails.md)_


At this point, your repo is already “infra-as-code”. Step 12 is the *operational contract* that keeps upgrades boring:

* a **release** is a specific git revision (and thus a specific `flake.lock`)
* you **promote** that revision through environments (canary → staging → fleet)
* you always have a **rollback lane** (deploy-rs magicRollback + NixOS generations + ZFS)

---

## 12.1 What “a release” means in a NixOS flake world

**Definition:**
A release is a *git ref* (tag or branch) that pins:

* `flake.lock` (real dependency graph)
* all your host modules, profiles, and policies
* any sops metadata / secrets references

That’s it. No “package version” hand-waving.

**Practical convention that works well:**

* `main` is always deployable
* “known-good” revisions are tagged:

  * `rYYYY.MM.DD` (ops-friendly)
  * or semantic tags `v0.4.0` (product-ish)
* optional: a tiny `VERSION` file purely for humans

---

## 12.2 The promotion pipeline (canary → staging → fleet)

### Stages

* **Canary**: 1 node per role (one k3s server, one agent, one GPU worker, etc.)
* **Staging**: a small but representative subset (e.g., core + 1–2 edges)
* **Fleet/Prod**: everything else

### Add stage metadata to inventory

Extend `lib/nodes.nix` to carry a stage:

```nix
{
  core-a = { system = "x86_64-linux"; sshHost = "192.0.2.10"; role = "k3sServer"; tags = [ "impermanent" ]; stage = "canary"; };
  edge-a = { system = "x86_64-linux"; sshHost = "192.0.2.21"; role = "k3sAgent";  tags = [ "impermanent" ]; stage = "canary"; };

  edge-b = { system = "x86_64-linux"; sshHost = "192.0.2.22"; role = "k3sAgent";  tags = [ "impermanent" ]; stage = "staging"; };

  gpu-a  = { system = "x86_64-linux"; sshHost = "192.0.2.31"; role = "gpuNode";   tags = [ "impermanent" "gpu" ]; stage = "fleet"; };
}
```

Then create a tiny helper to compute groups.

---

## 12.3 Group selection (deploy-rs and colmena options)

## Option A (cleanest for group deploys): Colmena for “apply by stage”

Colmena has first-class “operate on a subset of nodes” behavior (tags / selection patterns), so it’s naturally good at “canary first, then staging”.

If you already prefer deploy-rs for magicRollback, you can still use colmena *only* for “group selection” while keeping deploy-rs for high-risk nodes—many people do both.

## Option B: deploy-rs + generated “group targets”

deploy-rs doesn’t natively do “deploy all nodes with stage=canary” the way colmena does, so advanced setups generate helper scripts/targets that iterate hostnames in a group.

You already have `just`—so we’ll do it there.

---

## 12.4 A concrete rollout contract (the thing you actually follow)

## Release cut

1. Ensure green:

   * `just fmt && just lint && just check`
   * build the critical closures (or all) in CI
2. Merge to `main`
3. Create a tag:

   * `git tag -a r2026.03.03 -m "release r2026.03.03"`
   * `git push --tags`

## Promotion

4. Deploy **canary**
5. Run health checks (below)
6. Deploy **staging**
7. Run health checks again
8. Deploy **fleet**
9. Optional: mark promotion complete (GitHub release notes / changelog entry)

---

## 12.5 Health checks (minimal, fast, high signal)

You want checks that catch 90% of breakage in ~60 seconds.

## Base NixOS checks (any node)

Run after deploy:

* SSH still works (deploy-rs magicRollback already watches this)
* `systemctl is-system-running --wait`
* `journalctl -p err..alert -b --no-pager | tail -200`

## ZFS/impermanence checks (if enabled)

* `zpool status -x` (should say all pools are healthy)
* `zfs list` (datasets mounted where you expect)
* Reboot-canary test (only occasionally, but after storage changes): confirm `/persist` survived and root reset behavior matches your design

## k3s checks (cluster nodes)

From a control point:

* `kubectl get nodes -o wide`
* `kubectl get pods -A | egrep -i 'CrashLoopBackOff|Error|ImagePullBackOff' || true`
* if you run MetalLB / ingress: check those pods are healthy

## GPU node checks (if applicable)

* `nvidia-smi`
* container injection sanity (one known image, quick runtime check)

The point isn’t to be perfect, it’s to be *consistently* good.

---

## 12.6 “No surprise” change classes

This is the key policy that keeps your fleet stable:

### Safe to rollout broadly (after canary)

* userland tool changes
* home-manager changes
* most service config changes
* adding packages

### Canary + staging required

* kernel bumps / boot loader changes
* NVIDIA driver changes
* ZFS module/kernel changes
* k3s version changes or critical flags changes
* firewall / network stack changes
* secrets layout / sops key path changes

### Canary only + scheduled window

* disk layout / disko changes
* impermanence persistence path changes
* anything that could affect boot or SSH reachability

---

## 12.7 Rollback doctrine (so you’re never stuck)

You already have multiple rollback planes; Step 12 is “when to use which”.

### If a deploy breaks connectivity

* deploy-rs magicRollback should auto-revert
* if not: reboot and choose previous NixOS generation

### If connectivity is fine but a service is broken

* `sudo nixos-rebuild --rollback` on that node, or redeploy the prior tag

### If data/config state is broken (rare if you isolate state)

* ZFS snapshot rollback (dataset-scoped: `/persist` or `/home`, not the world)

Make it policy: **roll back first, debug after service is restored.**

---

## 12.8 CI/CD promotion: build once, deploy many

The “advanced dev” pattern is **two-phase**:

1. **Build + push closures to cache**

   * builder/CI builds `.#nixosConfigurations.<host>.config.system.build.toplevel`
   * push store paths to your cache (Attic/Cachix)
2. **Deploy by substitution**

   * nodes mostly download, not compile
   * faster + more predictable

This is what makes canary/staging/fleet rollouts feasible without waiting on compilation.

---

## 12.9 Turn it into ergonomic `just` commands

Add a small script that extracts node lists by stage from `lib/nodes.nix` (or generate lists in Nix and write them to JSON as a flake output—either works).

**Simple approach (works today):** maintain tiny text lists:

```
ops/groups/canary.txt
ops/groups/staging.txt
ops/groups/fleet.txt
```

Then add in `justfile`:

```make
deploy-group group:
  @while read -r host; do \
    echo "==> deploying $$host"; \
    nix run github:serokell/deploy-rs -- .#$$host; \
  done < ops/groups/{{group}}.txt
```

Now your muscle memory becomes:

```bash
just deploy-group canary
# run checks
just deploy-group staging
# run checks
just deploy-group fleet
```


---


## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
