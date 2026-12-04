SELECT
	OBJECT_NAME(IPS.object_id) NombreTabla,
	I.name NombreIndice,
	IPS.index_type_desc TipoEstructura,
	IPS.alloc_unit_type_desc TipoUnidadAsignacion,
	IPS.page_count TotalPaginas_8KB,
	(IPS.page_count * 8) / 1024 TamañoRealMB,
	IPS.avg_page_space_used_in_percent	DensidadDePaginas,
	IPS.avg_fragmentation_in_percent PorcentajeFragmentacion,
	IPS.record_count TotalRegistros
FROM sys.dm_db_index_physical_stats(DB_ID(), OBJECT_ID('dbo.Users'), NULL, NULL, 'DETAILED') IPS
INNER JOIN sys.indexes I
	ON IPS.object_id = I.object_id
	AND IPS.index_id = I.index_id
ORDER BY I.name, IPS.page_count
