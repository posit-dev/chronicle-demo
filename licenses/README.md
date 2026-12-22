# License files

Put a license file for each product here before starting either setup:

- `connect.lic` for Posit Connect
- `workbench.lic` for Posit Workbench
- `package-manager.lic` for Posit Package Manager

Git ignores `*.lic` files in this folder, so they stay out of commits.

To keep the license files somewhere else, set `CONNECT_LICENSE_FILE`, `WORKBENCH_LICENSE_FILE`, and `PACKAGE_MANAGER_LICENSE_FILE` in `.env` or on the command line.

Workbench session data needs the Monitoring feature in the Workbench license.
