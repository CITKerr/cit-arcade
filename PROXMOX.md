# Run CIT Arcade on Proxmox VE

This guide runs the shared CIT Arcade in a Linux virtual machine (VM) on Proxmox VE, using the repository's Docker Compose setup. A VM keeps Docker's kernel and networking requirements separate from the Proxmox host. Do not install the arcade or Docker directly on the Proxmox host.

## 1. Create a Linux VM

In the Proxmox web interface:

1. Upload a Debian 12 or Ubuntu Server ISO to a Proxmox storage that supports ISO images.
2. Select **Create VM**. Choose a name such as `cit-arcade`, attach the ISO, and use the Linux guest defaults.
3. Allocate at least 2 CPU cores, 2 GiB of memory, and a 16 GiB disk. Allow more disk space if members will upload large games; there is no application-level upload size cap.
4. Connect the network adapter to your LAN bridge, usually `vmbr0`. Use DHCP with a reservation in your router, or configure a static IP in the guest so its address remains stable.
5. Install the operating system, enable SSH if desired, and update it:

   ```sh
   sudo apt update
   sudo apt upgrade -y
   ```

Use the VM's console in Proxmox or SSH to continue. Replace example addresses below with the address assigned to your VM.

## 2. Install Docker Engine and Compose

Follow Docker's official installation instructions for [Debian](https://docs.docker.com/engine/install/debian/) or [Ubuntu](https://docs.docker.com/engine/install/ubuntu/) inside the VM. Install the Docker Compose plugin as well, then confirm both commands are available:

```sh
docker --version
docker compose version
```

On a personal VM, you can run Docker commands with `sudo`. To run them without `sudo`, follow Docker's post-install steps, noting that membership in the `docker` group grants root-equivalent privileges.

## 3. Download and start the arcade

Install Git if needed, then clone the project:

```sh
sudo apt install -y git
git clone https://github.com/CITKerr/cit-arcade.git
cd cit-arcade
```

The default port is `8765`. To use another available port, create a `.env` file before starting Compose:

```sh
printf 'ARCADE_PORT=9000\n' > .env
```

Build and start the service:

```sh
sudo docker compose up -d --build
sudo docker compose ps
```

Open `http://<vm-ip>:8765` (or the port you selected) from a device on the same network. Find the VM's address with `ip addr` or in its Proxmox **Summary**. The VM's adapter must be attached to a network reachable by the devices that will use the arcade.

To see server logs or stop the service:

```sh
sudo docker compose logs -f arcade
sudo docker compose down
```

Start it again with `sudo docker compose up -d`. Uploaded games persist in the Docker volume across ordinary stops and rebuilds. Do not use `docker compose down -v` unless you intend to delete that volume and its games.

## 4. Allow network access

Only allow the chosen TCP port from networks that should use the arcade:

- If Proxmox VE Firewall is enabled, add an **IN** rule for the VM that accepts TCP on the selected port, restricted to your trusted LAN subnet.
- If a firewall is enabled inside the guest, add a matching rule there too. For example, with UFW and port `8765`:

  ```sh
  sudo ufw allow from 192.168.1.0/24 to any port 8765 proto tcp
  ```

Replace the example subnet with your trusted network. Also check any router or network firewall between the VM and its users.

## 5. Keep the VM and games backed up

Use Proxmox's **Backup** view to create a scheduled backup of the VM to storage configured for backups. A VM backup includes the guest disk and the arcade's Docker volume. Verify that backups complete and keep copies on storage separate from the Proxmox VM disk. You can also shut down the VM before creating an on-demand backup for a consistent, quiet copy.

To update the arcade later:

```sh
cd cit-arcade
git pull
sudo docker compose up -d --build
```

## Security

The arcade has no accounts or permissions: anyone who can reach it can upload games or permanently remove any game. It uses plain HTTP, and uploaded HTML is displayed as sandboxed browser content; Windows `.exe` files are download-only. Keep it on a trusted network. Do not forward the arcade port directly to the public internet. For remote access, use a VPN; public hosting requires HTTPS, authentication, and access controls in front of the arcade.
