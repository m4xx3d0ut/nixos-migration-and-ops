# Step 4 — Kubernetes-heavy lab profile (tools + local clusters + “real” lab nodes + day-2 ops)

_Track: Advanced 5/13 | [Repository Index](../../README.md) | [Primer Track](../primer/01-debian-source-export.md) | [Previous](./03-gpu-workstation.md) | [Next](./05-security-offsec-lab.md)_


This step gives you a **repeatable Kubernetes workstation** that can:

* run **ephemeral local clusters** (kind / k3d)
* run **real lab clusters** (k3s on VMs/bare metal)
* bootstrap add-ons **declaratively**
* support the “advanced dev” day-to-day loop: build → load/push → deploy → debug → reset

NixOS itself even nudges you toward **k3s** as the “less moving parts” entry for a cluster. ([NixOS Wiki][1])

---

## 4.1 Profiles: split into 3 lanes

### Lane A — `k8s-tools` (workstation CLI baseline)

Installs the CLI set you use constantly (kubectl/helm/k9s/etc).

### Lane B — `k8s-local` (kind/k3d + local registry + ingress patterns)

Optimized for fast inner-loop dev.

### Lane C — `k3s-node` (server/agent profiles)

For lab nodes you actually keep around (multi-VM, NUCs, etc.).

---

## 4.2 Profile A: `modules/profiles/k8s-tools.nix`

```nix
{ pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    kubectl
    kubernetes-helm
    k9s
    kustomize

    # day-2 helpers
    kubectx
    kubens
    stern
    kubectl-tree

    # policy / schema / lint (optional but common)
    kubeconform
    # kyverno  (if you want CLI)
    # krew     (if you use plugin workflows)
  ];
}
```

You’ll use these every day; keep them global.

---

## 4.3 Profile B: Local clusters (kind/k3d) + local registry

## 4.3.1 “Which local cluster tool?”

* **kind**: default model is “Kubernetes in Docker containers” ([Kind][2]) and it has a documented local-registry workflow ([Kind][3])
* **kind rootless providers**: supports rootless Docker/Podman/nerdctl (since kind 0.11.0) ([Kind][4])
* **k3d** (k3s in docker): can run against Podman via Docker API compat, but it’s explicitly “experimental” ([k3d.io][5])

In practice:

* If you want **maximum predictability** → kind (Docker provider)
* If you’re **Podman-first** → kind rootless provider (works, but keep expectations realistic; some workflows differ)

## 4.3.2 NixOS module to run a local registry

Use the built-in registry service (`services.dockerRegistry`). ([MyNixOS][6])

`modules/profiles/k8s-local-registry.nix`:

```nix
{ config, pkgs, lib, ... }:
{
  services.dockerRegistry = {
    enable = true;
    port = 5000;
    listenAddress = "127.0.0.1";
  };

  # Ensure your container runtime is enabled elsewhere (docker or podman).
}
```

## 4.3.3 kind + local registry (the fast dev loop)

kind’s own guide shows the “registry + kind + containerdConfigPatches” pattern. ([Kind][3])

Create `kind-config.yaml`:

```yaml
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
containerdConfigPatches:
- |-
  [plugins."io.containerd.grpc.v1.cri".registry.mirrors."localhost:5000"]
    endpoint = ["http://host.docker.internal:5000"]
```

Then:

* run registry (NixOS service)
* create cluster pointing at your config
* push images to `localhost:5000/yourimg:tag`
* deploy using that reference

If you’re on Linux (not Docker Desktop), you’ll often map the registry container onto the kind network instead of using `host.docker.internal`. The kind doc’s script demonstrates the “join the network” approach. ([Kind][3])

## 4.3.4 Ingress on kind

kind documents an ingress setup path (note its compatibility notes). ([Kind][7])

Reality check: for many dev loops, **port-forward** is still the simplest “works everywhere” method, even in upstream tutorials. ([docs.openfaas.com][8])
Use ingress when you specifically want hostnames, TLS, or multiple services.

---

## 4.4 Profile C: k3s nodes (server/agent) + declarative bootstrap

This is the “real lab cluster” lane: VMs/NUCs that stay up, run workloads, and behave like a small on-prem cluster.

## 4.4.1 k3s server profile

`modules/profiles/k3s-server.nix`:

```nix
{ config, pkgs, lib, ... }:
{
  services.k3s = {
    enable = true;
    role = "server";

    # If you’re doing HA with embedded etcd:
    # clusterInit = true;

    # Optional: disable packaged components you don’t want (see K3s docs)
    # disable = [ "traefik" "servicelb" ];
  };

  # Typical minimum for nodes to reach the API server.
  networking.firewall.allowedTCPPorts = [ 6443 ];
}
```

Port 6443 is the Kubernetes API; K3s calls out that servers need 6443 reachable by nodes. ([docs.k3s.io][9])

## 4.4.2 k3s agent profile

`modules/profiles/k3s-agent.nix`:

```nix
{ config, pkgs, lib, ... }:
{
  services.k3s = {
    enable = true;
    role = "agent";
    serverAddr = "https://192.0.2.10:6443";
    tokenFile = "/run/secrets/k3s.token";  # manage via sops-nix/agenix
  };
}
```

Those options (`role`, `serverAddr`, `tokenFile`, plus `manifests/charts/images`) are exposed directly by the NixOS k3s module. ([MyNixOS][10])

## 4.4.3 Networking ports you actually plan for

If you use Flannel VXLAN, nodes need UDP 8472. If you use Flannel WireGuard backend, UDP 51820/51821 are relevant. ([docs.k3s.io][9])
So your “cluster firewall profile” usually becomes:

* TCP 6443 (API)
* UDP 8472 (Flannel VXLAN) *or* UDP 51820/51821 (Flannel WireGuard)

## 4.4.4 Declarative bootstrap: manifests + charts + images

This is one of the big “advanced NixOS k3s” wins:

* `services.k3s.manifests` (auto-deploy manifests)
* `services.k3s.charts` / `services.k3s.autoDeployCharts` (helm controller bootstrapping)
* `services.k3s.images` (import images at startup)

These are explicitly called out in NixOS community examples and docs. ([NixOS Discourse][11])

## 4.4.5 Replacing ServiceLB with MetalLB (common homelab move)

K3s documents disabling `servicelb` when you want to run a different LB like MetalLB. ([docs.k3s.io][12])
And MetalLB’s own docs frame it as “LoadBalancer for bare metal clusters.” ([metallb.universe.tf][13])

Important operational gotcha: K3s warns that “critical flags must match across server nodes” or joining can fail. ([docs.k3s.io][14])
So: if you disable `servicelb` (or change CIDRs), make sure all servers match.

---

## 4.5 Day-to-day ops patterns (what advanced devs actually do)

## Pattern 1 — Two kubeconfigs, intentionally

* **Local**: kind/k3d context(s)
* **Lab**: k3s context(s)

K3s’ admin kubeconfig is at `/etc/rancher/k3s/k3s.yaml`. ([docs.k3s.io][15])
Copy it to `~/.kube/config` (or merge it) and adjust the server address for remote access if needed.

If you want non-root users on the node to read kubeconfig, K3s has `--write-kubeconfig-mode` (default 600, common is 644). ([docs.k3s.io][16])

## Pattern 2 — “Image workflow” depends on the cluster type

* **kind**: nodes run their own containerd; you either:

  * push to a local registry (fast loop) ([Kind][3])
  * or use kind’s image load patterns (good for quick tests) ([Kind][17])
* **k3s lab**: push to your registry (local or remote) and pull like normal

## Pattern 3 — Ingress vs port-forward

* Use **port-forward** for fastest “does it run” loop ([docs.openfaas.com][8])
* Use **ingress** when you need stable URLs / multi-service routing (kind has a guide) ([Kind][7])

## Pattern 4 — Reset is a feature, not a failure

* kind/k3d clusters are disposable: recreate often
* k3s nodes are declarative: rebuild/roll forward via flake, don’t hand-edit

## Pattern 5 — Bootstrap only what you mean

For k3s, be explicit about packaged components and replacements:

* disable `servicelb` when using MetalLB ([docs.k3s.io][12])
* keep server flags consistent across all servers ([docs.k3s.io][14])

---

## 4.6 Wire into suites (so hosts stay “one line”)

In `lib/suites.nix` add:

```nix
k8sWorkstation = [
  ../modules/profiles/k8s-tools.nix
  ../modules/profiles/k8s-local-registry.nix
];

k3sServer = [
  ../modules/profiles/k8s-tools.nix
  ../modules/profiles/k3s-server.nix
];

k3sAgent = [
  ../modules/profiles/k3s-agent.nix
];
```

Now a workstation host can include `suites.workstation ++ suites.k8sWorkstation`, and a node can include `suites.server ++ suites.k3sServer`, etc.

---

[1]: https://nixos.wiki/wiki/Kubernetes "Kubernetes - NixOS Wiki"
[2]: https://kind.sigs.k8s.io/docs/user/quick-start/ "Quick Start - kind - Kubernetes"
[3]: https://kind.sigs.k8s.io/docs/user/local-registry/ "kind – Local Registry - Kubernetes"
[4]: https://kind.sigs.k8s.io/docs/user/rootless/ "kind – Rootless - Kubernetes"
[5]: https://k3d.io/v5.8.3/usage/advanced/podman/ "Using Podman instead of Docker"
[6]: https://mynixos.com/nixpkgs/options/services.dockerRegistry "services.dockerRegistry"
[7]: https://kind.sigs.k8s.io/docs/user/ingress/ "Ingress - kind"
[8]: https://docs.openfaas.com/tutorials/local-kind-ingress/ "Local Ingress with KinD"
[9]: https://docs.k3s.io/installation/requirements "Requirements"
[10]: https://mynixos.com/options/services.k3s "services.k3s - MyNixOS"
[11]: https://discourse.nixos.org/t/declaring-k3s-with-helm-and-cluster/56787 "Declaring k3s with helm and cluster - Help"
[12]: https://docs.k3s.io/networking/networking-services "Networking Services"
[13]: https://metallb.universe.tf/concepts/ "Concepts :: MetalLB, bare metal load-balancer for Kubernetes"
[14]: https://docs.k3s.io/installation/configuration "Configuration Options"
[15]: https://docs.k3s.io/cluster-access "Cluster Access"
[16]: https://docs.k3s.io/cli/server "K3s server"
[17]: https://kind.sigs.k8s.io/docs/user/private-registries/ "Private Registries - kind - Kubernetes"

## Related Docs
- [Repository Index](../../README.md)
- [Advanced Track Start](./00-workstation-setup.md)
- [Primer Track Start](../primer/01-debian-source-export.md)
- [Next Advanced Doc](./05-security-offsec-lab.md)
