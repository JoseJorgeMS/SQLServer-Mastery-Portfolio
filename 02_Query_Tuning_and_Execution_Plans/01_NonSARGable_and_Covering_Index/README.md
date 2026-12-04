# Caso de Estudio 01: Predicado No-SARGable y Covering Index

## Problema de Negocio
Un reporte que consulta publicaciones de alto puntaje (`Score > 50`) de un año específico tarda demasiado en responder y consume excesivo I/O y CPU en el servidor.

## Diagnóstico Inicial (Antes)
Al activar el Plan de Ejecución Real (`Ctrl + M`) y `SET STATISTICS IO, TIME ON`, se detectaron dos cuellos de botella:
1. **Predicado No-SARGable:** Usar `YEAR(CreationDate) = 2013` impide que SQL Server busque en un índice (Index Seek), obligándolo a leer cada fila de la tabla (`Clustered Index Scan`).
2. **Falta de Covering Index:** Sin un índice que incluya `Title` y `ViewCount`, SQL Server tendría que hacer miles de `Key Lookups` hacia la tabla base.

![Plan de Ejecución Inicial](img/plan_before.png)

## Solución Aplicada (Después)
1. **Refactorización SARGable:** Se reemplazó `YEAR(CreationDate) = 2013` por el rango `CreationDate >= '2013-01-01' AND CreationDate < '2014-01-01'`.
2. **Creación de Covering Index:** Se creó `IX_Posts_CreationDate_Score_Covering` con llaves `(CreationDate, Score)` y columnas `INCLUDE (Title, ViewCount)`.

![Plan de Ejecución Optimizado](img/plan_after.png)

## Resultados Comparativos (Antes vs. Después)

| Métrica | Antes (Baseline) | Después (Optimizado) | Mejora (%) |
| :--- | :--- | :--- | :--- |
| **Operador Principal** | Clustered Index Scan | Index Seek | Eliminó escaneo completo |
| **Scan Count** | 5 | 1 | -80.00% (eliminó paralelismo innecesario) |
| **Logical Reads** | 4,204,085 (~32 GB) | 44,864 (~350 MB) | **-98.93%** |
| **CPU Time (ms)** | 31,578 ms (31.6 s) | 687 ms (0.69 s) | **-97.82%** |
| **Elapsed Time (ms)** | 814,653 ms (13m 34s) | 918 ms (0.92 s) | **-99.89%** |