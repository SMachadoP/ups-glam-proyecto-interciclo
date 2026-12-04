insert into public.filters(id,name,version,description,parameters,sort_order) values
('media','Media',1,'Media aritmética; kernel original float32 y extensión con ceros.','{"mask": {"default": 9, "values": [3, 9, 21]}}',1),
('nitidez','Nitidez',1,'Máscara [0,-1,0;-1,5,-1;0,-1,0], ceros fuera de la imagen.','{}',2),
('laplaciano','Laplaciano',1,'Máscara [0,1,0;1,-4,1;0,1,0]. Valor absoluto solo al visualizar.','{}',3),
('relieve','Relieve',1,'Convolución direccional [-2,-1,0;-1,1,1;0,1,2], más 128 para visualizar.','{}',4),
('radial_zoom_blur','Desenfoque Zoom Radial',1,'Promedio bilineal de 9 muestras por canal hacia el centro; convolución radial espacialmente variable, intensidad fija 0.2.','{"strength": {"default": 0.2, "min": 0.05, "max": 0.5}}',5),
('ups_ilustrado','UPS ilustrado',1,'Gauss 3×3, Sobel, paleta azul/amarillo y banda tipográfica UPS; composición GPU.','{"edge_strength": {"default": 1.5, "min": 0.2, "max": 4}}',6)
on conflict(id) do update set name=excluded.name,description=excluded.description,parameters=excluded.parameters;
