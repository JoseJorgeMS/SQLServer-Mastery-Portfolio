# Auditoría Multiservidor de Inventario, Backups y Jobs (PowerShell + dbatools)

## Problema que resuelve
Revisar manualmente en SSMS el estado de los respaldos, versiones y jobs fallidos en múltiples instancias de SQL Server consume horas y es propenso a errores humanos. Este script automatiza la recolección en segundos y genera reportes listos para auditoría.

## Qué genera `Invoke-SqlInventoryAudit.ps1`
Lee una lista de instancias desde `servers.txt` y exporta tres archivos CSV con marca de tiempo dentro de la carpeta `Reports/`:
1. **`01_Instance_Inventory_*.csv`:** Edición, versión exacta y nivel de parche (CU) de cada instancia.
2. **`02_Backup_Health_*.csv`:** Último respaldo Full, Diferencial y Log por base de datos, con una columna de diagnóstico automático (`OK`, `WARNING: Older than 7 days`, `CRITICAL: Never Backed Up`).
3. **`03_Failed_Jobs_*.csv`:** Historial de jobs de SQL Server Agent que fallaron en las últimas 24 horas.

## Requisitos
* PowerShell 5.1 o PowerShell 7+.
* Módulo `dbatools` instalado:
  ```powershell
  Install-Module dbatools -Scope CurrentUser