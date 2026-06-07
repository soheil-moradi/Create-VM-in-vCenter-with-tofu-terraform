# 🖥️ OpenTofu / Terraform — vSphere VM Deployment

> Deploy one or more vCenter VMs from a template (No change on disk 1 template vm) with full per-VM customization, strong security defaults, and input validation.

---

## 📁 Files

| File | Purpose |
|---|---|
| `main.tf` | Provider, data sources, VM resources |
| `variables.tf` | All variable definitions with types, defaults, and validation |
| `outputs.tf` | VM names, IPs, IDs, UUIDs printed after `apply` |
| `terraform.tfvars.example` | Non-secret infra and VM config — copy to `terraform.tfvars` |
| `secrets.auto.tfvars.example` | vSphere credentials — copy to `secrets.auto.tfvars` |
| `backend.tf.example` | Remote state backend example — rename to `backend.tf` |
| `.gitignore` | Prevents secrets, state, and plan files from being committed |

---

## 🚀 Quick Start

### 1️⃣ Clone / copy the files

```bash
cp terraform.tfvars.example terraform.tfvars
cp secrets.auto.tfvars.example secrets.auto.tfvars
```

### 2️⃣ Fill in your credentials

Edit `secrets.auto.tfvars`:

```hcl
vsphere_user     = "administrator@vsphere.local"
vsphere_password = "your-real-password"
vsphere_server   = "vcenter.example.local"

vsphere_allow_unverified_ssl = false
```

### 3️⃣ Fill in your environment

Edit `terraform.tfvars` — set your datacenter, cluster, datastore, network, template, and VM definitions.

### 4️⃣ Deploy

```bash
tofu init
tofu fmt
tofu validate
tofu plan -out=deploy.tfplan
tofu apply deploy.tfplan
```

---

## 🔐 Security Notes

### SSL verification
`vsphere_allow_unverified_ssl` defaults to **`false`**.  
Only set it to `true` in a temporary lab with self-signed certificates. In production, use a trusted vCenter certificate.

### Credentials
Secrets are stored in `secrets.auto.tfvars`, which OpenTofu/Terraform loads automatically. This file is in `.gitignore` and must **never** be committed.

**Alternative — environment variables (recommended for CI/CD):**

```bash
export TF_VAR_vsphere_user="administrator@vsphere.local"
export TF_VAR_vsphere_password="your-real-password"
export TF_VAR_vsphere_server="vcenter.example.local"
```

### State file
State files can contain sensitive data (IP addresses, UUIDs, etc.). For shared or production environments, use an **encrypted remote backend with state locking** — see `backend.tf.example`.

### Destroy protection 🛡️
To prevent accidental VM deletion in production, uncomment the lifecycle block in `main.tf`:

```hcl
lifecycle {
  prevent_destroy = true
}
```

---

## ⚙️ Configuration Reference

### Global defaults

These apply to all VMs unless overridden per VM:

| Variable | Description | Default |
|---|---|---|
| `vsphere_datacenter` | Datacenter name | *(required)* |
| `vsphere_cluster` | Compute cluster name | *(required)* |
| `vsphere_datastore` | Datastore name | *(required)* |
| `vsphere_network` | Port group name | *(required)* |
| `vsphere_template` | Template name | *(required)* |
| `vsphere_vm_folder` | VM folder path | `null` (root) |
| `vsphere_default_host` | Default ESXi host | `null` (DRS) |
| `clone_timeout` | Clone timeout (min) | `30` |
| `customization_timeout` | Customization timeout (min) | `20` |
| `wait_for_guest_net_timeout` | Guest net wait (min) | `5` |

### Per-VM options

Each VM in the `virtual_machines` map supports:

#### 🏗️ Infra overrides (all optional — fall back to global vars)
| Field | Description |
|---|---|
| `vsphere_datacenter` | Override datacenter |
| `vsphere_cluster` | Override compute cluster |
| `target_host` | Pin to a specific ESXi host |
| `target_datastore` | Override datastore |
| `network_adapter` | Override port group |
| `template` | Override template |
| `vsphere_vm_folder` | Override VM folder |

#### 🪪 Identity
| Field | Default | Description |
|---|---|---|
| `vm_name` | map key | VM display name in vCenter |
| `hostname` | map key | Guest OS hostname |
| `domain` | `"local"` | DNS domain |

#### 🌐 Networking
| Field | Default | Description |
|---|---|---|
| `ip_address` | *(required)* | Static IPv4 address |
| `netmask` | `24` | CIDR prefix length |
| `gateway` | *(required)* | Default gateway |
| `dns_servers` | *(required)* | List of DNS servers |
| `dns_suffixes` | `[]` | DNS search suffixes |

#### 💻 CPU
| Field | Default | Description |
|---|---|---|
| `cpu` | `2` | Total vCPUs (1–128) |
| `cores_per_socket` | `1` | Cores per vSocket |
| `cpu_hotplug` | `true` | CPU hot-add |

#### 🧠 Memory
| Field | Default | Description |
|---|---|---|
| `ram` | `2048` | RAM in MB (min 512) |
| `ram_hotplug` | `true` | Memory hot-add |

#### 💾 Disks
| Field | Default | Description |
|---|---|---|
| `disk1_size_gb` | `0` | OS disk size (0 = keep template size) |
| `disk1_storage_type_thin` | `true` | Thin provisioning |
| `disk1_storage_type_eager` | `false` | Eager-zero (thick only) |
| `disk2_size_gb` | `null` | Data disk (null = no disk) |
| `disk2_storage_type_thin` | `true` | |
| `disk2_storage_type_eager` | `false` | |
| `disk3_size_gb` | `null` | Third disk (null = no disk) |
| `disk3_storage_type_thin` | `true` | |
| `disk3_storage_type_eager` | `false` | |

> ⚠️ A disk cannot have both `thin_provisioned = true` and `eagerly_scrub = true`. Eager-zeroing only applies to thick-provisioned disks. Validation will catch this.

---

## 📊 Outputs

After `tofu apply`, the following are printed:

| Output | Description |
|---|---|
| `vm_names` | Map of key → VM display name |
| `vm_ip_addresses` | Map of key → guest IPv4 address |
| `vm_ids` | Map of key → vSphere MOID |
| `vm_uuids` | Map of key → VM UUID |

---

## 🔄 Useful Commands

```bash
# Format all .tf files
tofu fmt

# Validate configuration
tofu validate

# Preview changes
tofu plan

# Apply with a saved plan (safer)
tofu plan -out=deploy.tfplan
tofu apply deploy.tfplan

# Destroy all VMs (irreversible!)
tofu destroy

# Show current state
tofu show

# Refresh state from vSphere
tofu refresh
```

---

## 💡 Tips

- **Multiple datacenters:** Each VM can target a different datacenter via `vsphere_datacenter` override — the data sources resolve per unique value automatically.
- **DRS vs host pinning:** Leave `target_host` null (default) to let vSphere DRS place the VM. Set it to an ESXi hostname to pin placement.
- **Thick eager-zero disks:** Use `thin_provisioned = false` + `eagerly_scrub = true` for database or high-performance workloads. This zeroes the disk at creation time, preventing fragmentation and improving I/O predictability.
- **Production safety:** Uncomment `prevent_destroy = true` in `main.tf` before your first production `apply`.
