# privgaurd
🛡️ All-in-one privacy dashboard for Kali Linux — Tor routing, MAC randomization, UFW, encrypted vaults, leak testing, and emergency lockdown.
# 🛡️ PrivGuard

### All-in-One Privacy Dashboard for Kali Linux

PrivGuard is a Bash-based privacy toolkit designed for **Linux**. It brings several privacy and security utilities together behind a single interactive terminal menu.

> **Educational & Research Purposes Only**

PrivGuard is designed to help users understand and apply privacy practices on systems they own or are authorized to modify. It does **not** guarantee complete anonymity or protection.

---

## ✨ Features

### 🌐 Privacy Mode

* Routes system traffic through **Tor** using Anonsurf
* Randomizes the selected network interface's MAC address
* Disables swap
* Disables hibernation
* Checks connectivity after activation
* Automatically rolls back if connectivity breaks

### 🔥 Firewall

* Installs and enables **UFW**
* Blocks unsolicited incoming connections by default
* Allows outgoing connections by default

### 🧅 Tor Browser

* Installs Tor Browser through `torbrowser-launcher`

### 🔐 Password Management

* Installs **KeePassXC** for local password management

### 🧹 Metadata Removal

* Installs **mat2** for removing metadata from supported files

### 💬 Secure Messaging

* Installs **Signal Desktop**

### 🔒 Encrypted Vault

PrivGuard can create a password-protected **LUKS encrypted container** without repartitioning the disk.

Vault operations include:

* Create Vault
* Open Vault
* Close Vault
* Mount encrypted storage at `/mnt/privguard_vault`

> ⚠️ Losing the Vault passphrase means the encrypted data cannot be recovered.

### 🧪 Leak Test

The built-in leak test checks:

* Public IP address
* Tor exit-node status
* Current DNS servers

Browser-level WebRTC leaks are **not** tested automatically.

### 🚨 Panic Button

The emergency lockdown option:

* Closes Firefox, Tor Browser, and Signal Desktop
* Disconnects networking
* Clears the clipboard when `xclip` is available
* Locks the current session

### 👤 Separate Identity

Creates a separate Linux user with an encrypted home directory.

This can be used to maintain separation between different user identities, but it does **not** automatically anonymize network traffic.

### 🛠️ Emergency Network Fix

Attempts to restore network connectivity by:

* Stopping Anonsurf/Tor
* Resetting iptables
* Restoring DNS
* Re-enabling IPv6
* Restarting NetworkManager

### 🔄 Full Reset

Returns the system toward its normal state by:

* Disabling Privacy Mode
* Disabling UFW

It does **not** uninstall applications or delete Vaults/identities.

---

## 📋 Requirements

PrivGuard is intended for:

* **Linux**
* Bash
* `sudo`
* `apt`
* NetworkManager
* Internet connection for installing packages

The script automatically installs some first-run dependencies such as:

* `figlet`
* `lolcat`

Other components are installed only when their corresponding menu options are selected.

---

## 🚀 Installation

Clone or download the project and make the script executable:

```bash
chmod +x privguard.sh
```

Run it:

```bash
./privguard.sh
```

PrivGuard can optionally install itself globally as:

```bash
privguard
```

The script uses `/usr/local/bin/privguard` for the global installation.

---

## 🖥️ Main Menu

PrivGuard provides the following options:

```text
1)  Enable Privacy Mode
2)  Disable Privacy Mode
3)  Show Status
4)  Emergency Network Fix
5)  Install Tor Browser
6)  Install KeePassXC
7)  Install & Enable Firewall
8)  Install mat2
9)  Install Signal
10) DO EVERYTHING
11) What does this NOT protect against?
12) FULL RESET
13) Change Network Interface
14) Create Encrypted Vault
15) Open Vault
16) Close Vault
17) Leak Test
18) PANIC BUTTON
19) Create Separate Identity
20) License & Security Rules
0)  Exit
```

The script also supports a Whiptail-based menu if that mode is enabled.

---

## 🧅 Privacy Mode

When enabled, PrivGuard attempts to:

```text
Your System
     │
     ▼
   Anonsurf
     │
     ▼
     Tor Network
     │
     ▼
  Internet
```

It also randomizes the configured network interface's MAC address and disables swap/hibernation.

If connectivity testing fails after activation, PrivGuard automatically attempts to disable Privacy Mode and restore normal networking.

To disable it, select:

```text
2) Disable Privacy Mode
```

PrivGuard attempts to restore the original MAC address, DNS configuration, swap, hibernation, and NetworkManager state.

---

## 🔐 Encrypted Vault

PrivGuard can create a file-based LUKS container:

```text
Encrypted Vault
      │
      ▼
  LUKS Container
      │
      ▼
   ext4 filesystem
      │
      ▼
/mnt/privguard_vault
```

Example workflow:

```text
Create Vault
     ↓
Choose size
     ↓
Set LUKS passphrase
     ↓
Vault is opened
     ↓
Store files
     ↓
Close Vault
```

The Vault is stored in:

```text
~/.privguard_vault.img
```

and mounted at:

```text
/mnt/privguard_vault
```

The implementation uses `cryptsetup` and LUKS encryption.

---

## 🧪 Leak Test

PrivGuard provides a basic network privacy check:

```text
Public IP
    │
    ├── IP check
    │
    ├── Tor exit-node check
    │
    └── DNS configuration
```

It uses external services to check the public IP and Tor status.

> ⚠️ The leak test does **not** automatically test browser WebRTC leaks. Those must be checked from inside a browser.

---

## ⚠️ Limitations

PrivGuard does **not** provide complete anonymity.

Important limitations include:

### 💽 Disk Encryption

Privacy Mode does not encrypt your entire disk. If the device is lost or stolen, unencrypted files may remain accessible.

For full-disk protection, use an appropriate full-disk encryption setup.

### 🌐 Browser Fingerprinting

Routing traffic through Tor does not automatically prevent browser fingerprinting.

Fonts, screen characteristics, extensions, and browser configuration can still contribute to fingerprinting.

### 🔑 Logged-in Accounts

If you log into an account that identifies you, hiding your IP address does not make that account anonymous.

### 📁 File Metadata

Files can contain metadata such as device information or GPS data. PrivGuard provides `mat2` installation for manually removing supported metadata.

The project explicitly documents these limitations rather than claiming that the toolkit provides perfect anonymity.

---

## 🚨 Important Warnings

Some operations can significantly modify your system's networking configuration.

Pay particular attention to:

* **Privacy Mode**
* **UFW**
* **Emergency Network Fix**
* **FULL RESET**
* **PANIC BUTTON**
* **MAC address changes**
* **Encrypted Vault operations**

For example, enabling UFW may interfere with services such as SSH or file sharing unless the required ports are explicitly allowed.

The Panic Button disconnects networking and locks the session; networking must be restored manually afterward.

---

## 📁 Runtime Files

PrivGuard uses several system/user locations for its state:

```text
/var/lib/privguard/
├── state
├── iface
├── resolv.conf.bak
└── vault_loop

/var/log/privguard.log

~/.privguard_vault.img

/mnt/privguard_vault
```

These locations are defined directly in the script configuration.

---

## 🔒 Security & Responsible Use

PrivGuard is intended for:

* Personal privacy
* Security research
* Educational experimentation
* Systems you own
* Systems for which you have explicit authorization

Do **not** use it to conceal illegal activity, evade lawful investigation, or harm others.

The project itself states that it is **not an anti-forensics tool for wrongdoing**.

---

## 👨‍💻 Author

**pha9t0m**

PrivGuard v2.0

Built for educational and research purposes.

---

## 📄 License

No specific open-source license is declared in the provided script.

For the project's legal terms and security rules, refer to the built-in **License & Security Rules** section of PrivGuard.

---

> 🛡️ **PrivGuard — Privacy is a practice, not a button.**

