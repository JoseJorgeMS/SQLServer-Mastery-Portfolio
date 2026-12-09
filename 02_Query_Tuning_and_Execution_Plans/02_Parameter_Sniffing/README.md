# Caso de Estudio 02: Parameter Sniffing en Stored Procedures

## Problema de Negocio
Un *Stored Procedure* de reportes funciona rápido la mayor parte del día, pero de forma intermitente se vuelve extremadamente lento y dispara las lecturas de disco y el uso de CPU, aunque la consulta no haya cambiado.

## Diagnóstico Inicial (Antes)
SQL Server compila y guarda en caché (*Plan Cache*) el plan de ejecución basándose en el primer valor de parámetro que recibe:
1. Al ejecutarse primero con `@Reputation = 2` (pocas filas), SQL Server genera y guarda un plan con **Index Seek + Key Lookup**.
2. Al ejecutarse después con `@Reputation = 1` (cientos de miles de filas), reutiliza ese mismo plan, ejecutando cientos de miles de *Key Lookups* innecesarios en lugar de leer la tabla de corrido.

![Plan con Parameter Sniffing](img/plan_sniffing_bad.png)

## Solución Aplicada (Después)
Se agregó el hint `OPTION (RECOMPILE)` dentro de la consulta del *Stored Procedure*. Esto instruye al optimizador a generar un plan a la medida de cada parámetro:
* Para `@Reputation = 2` elige **Index Seek + Key Lookup**.
* Para `@Reputation = 1` elige **Clustered Index Scan**, eliminando el cuello de botella de los *Key Lookups*.

> **Nota técnica:** `OPTION (RECOMPILE)` es ideal para procedimientos con alta variación de datos (*data skew*) y baja/media frecuencia de ejecución. En procedimientos que corren miles de veces por segundo, se evalúan otras alternativas como índices *Covering* o dividir la lógica por rangos.

![Plan Optimizado](img/plan_fixed.png)

## Resultados Comparativos para `@Reputation = 1` (Antes vs. Después)

| Métrica | Antes (Plan Reutilizado) | Después (`OPTION (RECOMPILE)`) | Mejora (%) |
| :--- | :--- | :--- | :--- |
| **Operador Principal** | Index Seek + Key Lookup | Clustered Index Scan | Eliminó Key Lookups masivos |
| **Logical Reads** | 3340157 (25.5 GB) | 45184 (353 MB) | **-98.65%** |
| **CPU Time (ms)** | 2469 ms | 2343 ms | **-5.10%** |
| **Elapsed Time (ms)** | 7701 ms (7.701 s) | 5866 ms (8.866 s) | **-23.83%** |