# Programa Novamotos (uno solo por compu)

- `instalar-novamotos.bat`: instalador único. 0 = prueba sin SICAR. Las agencias se abren con `"agencias_listas": true` en `datos.json`.
- `agente.ps1`: programa base. Prende los módulos, imprime, corre SICAR y se actualiza solo cada 5 min. Si una versión falla, regresa a la anterior.
- `ventanas.ps1`: módulo de los cuadros de Tramitar venta. Solo abre ventas reales en las agencias de `"activas"` en `datos.json`.
- `datos.json`: vendedores y orígenes por agencia, segundos de espera.
- `extension/`: Registro Novamotos (financieras). Se carga una vez en el navegador; después se actualiza sola.
- `version.json`: versión, módulos y huella SHA-256 de cada archivo.

Para cambiar algo a distancia: editar, subir el número de `version`, recalcular las huellas y publicar.
Módulo nuevo: agregar el `.ps1`, su huella en `archivos` y una entrada en `modulos` (`tipo`: `siempre` o `cada` con `minutos`; `sucs`: `["*"]` o las agencias).
En la compu (`%LOCALAPPDATA%\NovamotosImprimir`): `registro.txt` y `programa\ventanas.log` son los registros; crear `actualizar.txt` actualiza ya; crear `programa\probar.txt` abre una venta de prueba.

## Paquetes (24-dic)
- `instalar-gerentes.bat`: todo (SICAR, impresora, cuadros de venta, compra, financieras) + Pendientes de gerentes + horario (prende 10:00 y 18:30, se apaga 23:00, hibernando).
- `instalar-vendedores.bat`: CRM como app, Pendientes de vendedores y financieras. Llave propia (`pnd_pide`): no imprime ni toca SICAR.
- Los dos instalan WhatsApp si falta y anclan a la barra CRM, WhatsApp, Claude, Maxikash, Galgo y Atrato (`equipo.ps1`, pide «Sí» de Windows).
- El asistente de financieras se prende en `version.json` (`sucs`); hoy solo en la compu de prueba.
