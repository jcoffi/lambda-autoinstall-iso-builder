
# Lambda Autoinstall ISO Builder

This script creates a customized Ubuntu ISO image for automated installation on Lambda Labs systems. The resulting ISO includes preseed configuration for unattended installation with custom settings.

## Features

- **Automated Installation**: Creates an Ubuntu ISO with preseed configuration for hands-off installation
- **Customizable Settings**: Supports custom hostname, username, and password
- **SSH Key Integration**: Optionally inject SSH public keys for key-based authentication
- **Security Options**: Can disable password authentication for SSH key-only access
- **Lambda Stack Integration**: Automatically installs Lambda Labs stack post-installation
- **UEFI/BIOS Support**: Creates bootable ISO for both UEFI and legacy BIOS systems

## Requirements

The script automatically installs the following required packages:
- `xorriso` - ISO creation and manipulation
- `p7zip-full` - ISO extraction utilities
- `genisoimage` - ISO image generation
- `rsync` - File synchronization
- `wget` - File downloading
- `whois` - Password hashing utilities
- `isolinux` - Boot loader components

## Usage

### Basic Usage

```bash
./build_lambda_autoinstall.sh "your-password"
```

### With Custom Options

```bash
./build_lambda_autoinstall.sh "your-password" \
  --hostname "my-server" \
  --username "myuser" \
  --ssh-key ~/.ssh/id_ed25519.pub \
  --key-auth-only
```

### Read Password Interactively

```bash
./build_lambda_autoinstall.sh -
```

## Options

| Option | Description | Required |
|--------|-------------|----------|
| `passphrase` | Password for the new user (or `-` to prompt) | Yes |
| `--ssh-key <file>` | Path to SSH public key to inject | No |
| `--key-auth-only` | Disable SSH password authentication (requires `--ssh-key`) | No |
| `--iso-url <url>` | Override ISO download URL | No |
| `--hostname <name>` | Hostname for installed system (default: `lambda-server`) | No |
| `--username <name>` | Username to create (default: `ubuntu`) | No |
| `--help` | Show help message | No |

## What It Does

1. **Downloads Base ISO**: Fetches the official Lambda Labs Ubuntu recovery ISO
2. **Extracts Contents**: Extracts the ISO filesystem for modification
3. **Creates Preseed Configuration**: Generates an automated installation configuration with:
   - Custom hostname and username
   - Hashed password for security
   - Partitioning setup (LVM)
   - Package selection (Ubuntu desktop)
   - Boot loader configuration
4. **Injects SSH Keys**: Optionally adds SSH public keys to the authorized_keys file
5. **Configures SSH**: Optionally disables password authentication for enhanced security
6. **Modifies Boot Parameters**: Updates boot configuration to use preseed for automated installation
7. **Rebuilds ISO**: Creates a new bootable ISO with all customizations
8. **Preserves Boot Support**: Maintains both UEFI and legacy BIOS boot capability

## Output

The script creates a new ISO file: `~/lambda-recovery-autoinstall.iso`

This ISO will:
- Boot automatically and start the Ubuntu installer
- Use the provided configuration without user interaction
- Create the specified user account with the given password
- Install SSH keys if provided
- Configure SSH security settings as requested
- Install the Lambda Labs stack automatically

## Security Notes

- Passwords are hashed using SHA-512 before being included in the ISO
- SSH private keys are never stored in the ISO - only public keys are added
- The script cleans up temporary files after completion
- Root privileges are required for package installation and ISO manipulation

## Examples

### Basic Automated Installation
```bash
./build_lambda_autoinstall.sh "SecurePassword123"
```

### With SSH Key Access
```bash
./build_lambda_autoinstall.sh "SecurePassword123" --ssh-key ~/.ssh/id_rsa.pub
```

### Key-Only Authentication (Recommended)
```bash
./build_lambda_autoinstall.sh "SecurePassword123" \
  --ssh-key ~/.ssh/id_ed25519.pub \
  --key-auth-only
```

### Custom Server Configuration
```bash
./build_lambda_autoinstall.sh "SecurePassword123" \
  --hostname "prod-server-01" \
  --username "admin" \
  --ssh-key ~/.ssh/production_key.pub
```

## Troubleshooting

- **Download Issues**: Ensure internet connectivity for downloading the base ISO
- **Package Installation**: The script installs required packages automatically
- **ISO Size**: The resulting ISO is large (~9.7GB) due to included Ubuntu desktop
- **Boot Testing**: The ISO supports both UEFI and legacy BIOS boot systems
- **Verification**: Use `qemu-system-x86_64` or similar to test ISO bootability

## License

This project is provided as-is for use with Lambda Labs systems.
