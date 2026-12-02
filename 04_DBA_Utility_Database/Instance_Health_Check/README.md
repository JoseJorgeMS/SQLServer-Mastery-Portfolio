# Diagnóstico de Salud de Instancia (Instance Health Check)

## Problema que resuelve
Al recibir un servidor SQL Server existente o iniciar una auditoría de consultoría, la causa más frecuente de lentitud silenciosa no son las consultas, sino las **configuraciones por defecto** de la instancia (memoria sin límite, `MAXDOP = 0`, `Cost Threshold = 5` o un solo archivo de `TempDB`).

Este script permite detectar esos focos rojos en segundos antes de profundizar en el afinamiento de consultas.

## Qué evalúa `Instance_Health_Check.sql`

### 1. Resumen de Hardware y Versión
Obtiene la edición, versión exacta, nivel de *Cumulative Update* (CU), cantidad de CPUs lógicos, memoria RAM física del servidor y la fecha del último reinicio.

### 2. Configuraciones Críticas de la Instancia (`sys.configurations`)
Evalúa y clasifica automáticamente (`OK`, `REVIEW`, `WARNING`, `CRITICAL`) cinco parámetros clave:
* **`max server memory (MB)`:** Si está en su valor por defecto (`2147483647`), SQL Server puede consumir toda la RAM y asfixiar al sistema operativo. Debe limitarse dejando memoria libre para Windows.
* **`max degree of parallelism (MAXDOP)`:** En `0`, una sola consulta puede acaparar todos los CPUs. En servidores con más de 8 núcleos se recomienda ajustarlo a `8` o al número de núcleos por nodo NUMA.
* **`cost threshold for parallelism`:** El valor por defecto (`5`) es demasiado bajo para el hardware actual y provoca paralelismo innecesario en consultas pequeñas. El estándar moderno arranca en `50`.
* **`optimize for ad hoc workloads`:** Activarlo (`1`) evita que el *Plan Cache* se llene de planes de ejecución que solo se usan una vez, ahorrando memoria.
* **`backup compression default`:** Activarlo (`1`) reduce drásticamente el tamaño de los respaldos en disco y acelera tanto el backup como la restauración.

### 3. Auditoría de `TempDB`
Revisa tres reglas básicas para evitar contención en disco y memoria:
* **Cantidad de archivos de datos:** Tener un solo archivo en servidores con múltiples CPUs genera cuellos de botella.
* **Tamaño uniforme:** Todos los archivos de datos de `TempDB` deben tener exactamente el mismo tamaño inicial para que funcione el algoritmo de llenado proporcional (*Proportional Fill*).
* **Crecimiento fijo (`Autogrowth`):** Detecta si algún archivo crece por porcentaje (`%`), lo cual debe cambiarse a crecimientos fijos en MB.

## Cómo ejecutarlo
1. Abre `Instance_Health_Check.sql` en SQL Server Management Studio (SSMS).
2. Conéctate a la instancia objetivo y ejecútalo.
3. **Seguridad:** Es 100% de solo lectura (no modifica ninguna configuración) y solo requiere el permiso `VIEW SERVER STATE`.