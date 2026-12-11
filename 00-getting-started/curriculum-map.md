# Curriculum Map — Every Competency → Where It's Covered

Source: Linux Foundation exam pages, December 2026 (exam environment Kubernetes v1.37).
Competencies are paraphrased. Re-check the official pages for changes.

Legend: **M02§3** = module 02, section 3 · **L** = has a lab

## CKA

### Troubleshooting — 30%

| Competency | Where |
|---|---|
| Troubleshoot clusters and nodes | M11§3–4 L, M09 |
| Troubleshoot cluster components | M11§3 L, M01§2 |
| Monitor cluster and application resource usage | M08§4 L |
| Manage and evaluate container output streams | M08§3 L |
| Troubleshoot services and networking | M11§5 L, M06 |

### Cluster Architecture, Installation & Configuration — 25%

| Competency | Where |
|---|---|
| Manage role-based access control (RBAC) | M05§3 L |
| Prepare underlying infrastructure for installing a cluster | M09§2 L, `scripts/prep-node.sh` |
| Create and manage clusters using kubeadm | M09§2–3 L |
| Manage the lifecycle of clusters (upgrades, etcd) | M09§4–5 L |
| Implement and configure a highly-available control plane | M09§6 |
| Use Helm and Kustomize to install cluster components | M10§1–2 L |
| Understand extension interfaces (CNI, CSI, CRI, etc.) | M10§4 |
| Understand CRDs, install and configure operators | M10§3 L |

### Services & Networking — 20%

| Competency | Where |
|---|---|
| Understand connectivity between Pods | M06§1 |
| Define and enforce Network Policies | M06§6 L |
| Use ClusterIP, NodePort, LoadBalancer service types and endpoints | M06§2 L |
| Use the Gateway API to manage Ingress traffic | M06§5 L |
| Know how to use Ingress controllers and Ingress resources | M06§4 L |
| Understand and use CoreDNS | M06§3 L |

### Workloads & Scheduling — 15%

| Competency | Where |
|---|---|
| Understand application deployments, perform rolling updates and rollbacks | M02§4 L |
| Use ConfigMaps and Secrets to configure applications | M04 L |
| Configure workload autoscaling | M02§6 L |
| Understand primitives used to create robust, self-healing deployments | M02§3–4, M08§1 |
| Configure Pod admission and scheduling (limits, node affinity, etc.) | M03 L, M05§4 |

### Storage — 10%

| Competency | Where |
|---|---|
| Implement storage classes and dynamic volume provisioning | M07§4 L |
| Configure volume types, access modes and reclaim policies | M07§2–3 L |
| Manage persistent volumes and persistent volume claims | M07§3 L |

## CKAD

### Application Design and Build — 20%

| Competency | Where |
|---|---|
| Define, build and modify container images | M12 L |
| Choose and use the right workload resource (Deployment, DaemonSet, CronJob, etc.) | M02§1,3,5 L |
| Understand multi-container Pod design patterns (sidecar, init, others) | M02§2 L |
| Utilize persistent and ephemeral volumes | M07 L |

### Application Deployment — 20%

| Competency | Where |
|---|---|
| Use Kubernetes primitives to implement common deployment strategies (blue/green, canary) | M02§7 L |
| Understand Deployments and how to perform rolling updates | M02§4 L |
| Use the Helm package manager to deploy existing packages | M10§1 L |
| Kustomize | M10§2 L |

### Application Observability and Maintenance — 15%

| Competency | Where |
|---|---|
| Understand API deprecations | M08§6 L |
| Implement probes and health checks | M08§1 L |
| Use built-in CLI tools to monitor Kubernetes applications | M08§4 L |
| Utilize container logs | M08§3 L |
| Debugging in Kubernetes | M08§5 L, M11§2 |

### Application Environment, Configuration and Security — 25%

| Competency | Where |
|---|---|
| Discover and use resources that extend Kubernetes (CRD, Operators) | M10§3 L |
| Understand authentication, authorization and admission control | M05§1–2 |
| Understand requests, limits, quotas | M03§1–2 L |
| Understand ConfigMaps | M04§1 L |
| Define resource requirements | M03§1 L |
| Create & consume Secrets | M04§2 L |
| Understand ServiceAccounts | M05§3 L |
| Understand application security (SecurityContexts, Capabilities, etc.) | M05§5 L |

### Services and Networking — 20%

| Competency | Where |
|---|---|
| Demonstrate basic understanding of NetworkPolicies | M06§6 L |
| Provide and troubleshoot access to applications via services | M06§2 L, M11§5 |
| Use Ingress rules to expose applications | M06§4 L |
