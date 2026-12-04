# Análisis de Anatomía Física y Almacenamiento (Storage Engine)

## 1. El Problema / Objetivo
Comprender cómo SQL Server almacena físicamente la tabla `Users` de la base de datos StackOverflow2013 a nivel de motor. El objetivo es analizar la cantidad de páginas de 8KB asignadas, la densidad de llenado de dichas páginas y su nivel de fragmentación física para predecir el impacto en el *Buffer Pool* durante lecturas masivas.

## 2. Entorno de Pruebas
* **Motor de Base de Datos:** SQL Server 2025 Developer Edition.
* **Arquitectura de Archivos:** Base de datos distribuida estratégicamente en 4 archivos de datos (1 `.mdf`, 3 `.ndf`) de 13,000 MB cada uno, optimizando el paralelismo de I/O y mitigando la contención de asignación.

## 3. Método de Medición
Se utilizó la función de sistema `sys.dm_db_index_physical_stats` ejecutada en modo `DETAILED` mediante cruce con `sys.indexes` para obtener una lectura exhaustiva de la estructura del árbol B/B+ y de las unidades de asignación LOB/IN_ROW. 
* [Ver script SQL utilizado](01_Analisis_Fisico_Users.sql)

## 4. Resultados Obtenidos
La ejecución en modo `DETAILED` reveló la arquitectura multinivel (B-Tree) de los índices, diferenciando los niveles hoja de los niveles intermedios y raíz.

**Estructura Principal (Clustered Index: `PK_Users_Id`)**
* **Total de Registros:** 2,465,713 usuarios.
* **Páginas de 8KB (Nivel Hoja):** 44,364 páginas (`IN_ROW_DATA`).
* **Tamaño Real en Disco:** 346 MB.
* **Densidad Promedio de Página:** 96.6% de llenado.
* **Fragmentación Física:** 0.37% (Prácticamente nula).
* **Datos Fuera de Fila (LOB):** Se detectaron 62 páginas asignadas a `LOB_DATA` (presumiblemente campos `NVARCHAR(MAX)` como la biografía del usuario).

**Estructura Secundaria (Non-Clustered Index: `IX_Users_CreationDate_Reputation`)**
* **Páginas de 8KB (Nivel Hoja):** 13,790 páginas.
* **Tamaño Real en Disco:** 107 MB.
* **Densidad Promedio de Página:** 99.7% de llenado.
* **Fragmentación Física:** 0.08%.

## 5. Conclusión Técnica
El análisis de `sys.dm_db_index_physical_stats` expone un estado de almacenamiento altamente optimizado para el nivel hoja de ambos índices. 

Primero, la **densidad de página superior al 96%** en los niveles hoja indica una excelente utilización del I/O y de la memoria RAM. Si un proceso necesita cargar la tabla entera de usuarios, consumirá exactamente 346 MB del *Buffer Pool*, sin desperdiciar memoria en espacios vacíos (lo cual previene caídas prematuras del *Page Life Expectancy*).

Segundo, la salida de la consulta revela la **estructura anatómica del B-Tree**. Se observan múltiples filas para el mismo índice porque el motor reporta cada nivel del árbol. En el Clustered Index, el nivel hoja tiene 44,364 páginas; el nivel intermedio tiene 164 páginas (con 99.39% de fragmentación, que es normal e irrelevante para el rendimiento); y el nivel raíz tiene 1 página. 

Finalmente, **la fragmentación a nivel hoja (0.37% y 0.08%) es estadísticamente insignificante**. Una intervención de mantenimiento (`ALTER INDEX REBUILD` o `REORGANIZE`) en este momento sería un desperdicio de CPU, generación innecesaria de registros en el *Transaction Log* y un bloqueo inútil de recursos. La presencia de 62 páginas de `LOB_DATA` indica que algunos registros excedieron el límite de 8,060 bytes por fila o utilizan tipos de datos *Large Object*, forzando al motor a almacenar esos datos específicos fuera de la página principal.