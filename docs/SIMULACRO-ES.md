# Simulacro: cliente "Pixel Fox"

> **Versión 0.33 (22 de diciembre):** usa la página nueva [Simulacro-Pixel-Fox-0.33.html](v0.33/Simulacro-Pixel-Fox-0.33.html) (12 pasos con capturas, lo que cambió por tus notas y cuadros para anotar) y el [Manual en PDF](v0.33/Manual-Pixel-Fox-0.33.pdf). Lo de abajo es la versión anterior.

Vamos a hacer como si el cliente **Pixel Fox** te pidiera su rótulo de ~1 m de alto. Como el letrero ya está hecho, sabemos qué debería salir en cada paso y vemos rápido dónde el programa se equivoca.

**Cómo hacerlo**
- Un paso a la vez, en orden. No hace falta hacerlo todo en un día.
- En cada paso hay un cuadro **Anota**. Respóndelo en un correo corto (por ejemplo: «Paso 2: OK. Paso 3: me dio 2 fuentes y yo usé 1»). Fotos o capturas ayudan mucho.
- Si algo no se entiende, **eso también es un resultado**: anótalo y sigue con el siguiente paso.

Necesitas: el PC con Windows, el teléfono Android, el letrero Pixel Fox con su ESP32, y el diseño en Illustrator o Aspire.

---

## Paso 0. Instalar la última versión (10 min)

1. Descarga desde la página de versiones (link en el correo): el **zip de Windows**, el **APK** y el **firmware** (`.bin`).
2. PC: descomprime el zip y abre `pixelfox_mapper.exe`. Teléfono: instala el APK encima del anterior.
3. Firmware: en el navegador entra a la IP del letrero → *Config* → *Security & Updates* → *Manual OTA Update* → elige el `.bin`.

> **Anota:** ¿se instaló todo sin problemas? ¿Qué versión dice la app abajo?

---

## Paso 1. El cliente pide el rótulo: Planificador (PC, 20 min)

1. Inicio → **Planificador**.
2. **Mi empresa** (arriba): tu nombre, dirección, teléfono y logo. Sale en todos los PDF.
3. Arriba a la izquierda, botón azul **Importar mi diseño (SVG o DXF)**: elige tu archivo del Pixel Fox (`.svg` de Illustrator; textos convertidos a curvas).
4. **Colores de línea**: toca el **verde** (las formas con LED). Las líneas rojas (corte), azules (tira de separación) y las demás desaparecen.
   Debajo, en **Letrero sándwich**, elige **rojo** como línea de corte y **azul** como guía de la tira 30 mm: el programa calcula, como referencia, los m² de PVC (base + frente), los metros de tira y el film.
5. Toca **Unir formas cercanas**: quedan **2 grupos**, el **Zorro** (todas sus piezas) y el **Texto**. Ponles nombre.
6. Escribe el **ancho real** del rótulo y elige la **cinta que usaste** (WS2812B 5 V, 30 LED/m). Deja **Relleno** y **Agregar 2 grupos**.
7. En el grupo **Zorro** toca **Dibujar la cinta** y **dibuja tú la cinta como la pegaste** (clic donde va cada tira; clic derecho termina la línea). El programa cuenta LED, cortes, soldaduras y cable mientras dibujas. Si quieres un punto de partida, **Sugerir cintas (opcional)** y luego corriges. **Guardar**. Lo mismo en **Texto**.
8. Abre **Mapa y vista de noche**: verás la cinta dibujada y su recorrido.

**Debería pasar:** el programa cuenta los LED con la cinta que dibujaste. Tu letrero real tiene **116 en el zorro y 74 en el texto**. Si sale distinto, revisa el **ancho real** y dibuja las tiras que faltan, y mira cómo cambia la cuenta. Que la cinta pase unos milímetros del borde no da aviso.

(El modo **Contorno** queda solo para neón o cinta que va por el borde.)

> **Anota:** ¿cuántos LED calculó en cada grupo? ¿Qué tan lejos quedó de 116 y 74? ¿Fue fácil dibujar la cinta como tú la pones? ¿Los m² de PVC y los metros de tira se parecen a lo que usaste? ¿Algo que no supiste dónde estaba?

---

## Paso 2. Tus precios: Biblioteca (15 min)

1. En el Planificador → **Biblioteca**.
2. Busca y cambia el precio de solo estos 5: **ESP32**, **cinta WS2812B 5 V 30 LED/m**, **fuente 5 V**, **PVC 5 mm** y **ACM 3 mm**. Usa lo que pagas en AliExpress o en tu proveedor de Santiago.
3. En **Dónde se compra** pon *AliExpress* o *Local*.

(Si prefieres Excel: **Exportar CSV**, cambias los precios, **Importar CSV**.)

> **Anota:** ¿fue fácil encontrar y cambiar los precios? ¿Falta algún producto que siempre usas?

---

## Paso 3. Lo que hay que comprar y armar (15 min)

Mira las pestañas **2 · Resultado** y **3 · Compras**.

**Debería pasar:** te dice cuántas **fuentes**, qué **cable**, **fusibles**, dónde **inyectar corriente** y qué salida del ESP32 usa cada grupo.

> **Anota:** compara con lo que tú **realmente usaste** en el Pixel Fox: fuente (¿cuántos amperes?), cables, fusible. ¿Qué sobra o qué falta en la lista de compra?

---

## Paso 4. La cotización para el cliente (10 min)

1. Pestaña **4 · Cotización**: pon el nombre del cliente (Pixel Fox), tu **margen**, tus **horas** y el **IVA**.
2. Botón **Cotización PDF**. Ábrela.
3. También **Lista de compra PDF** (pestaña 3) y **Guía de armado PDF** (pestaña 5).

> **Anota:** ¿le mandarías esa cotización a un cliente real? ¿Qué cambiarías (textos, orden, datos)? ¿El precio final se parece a lo que tú cobrarías?

---

## Paso 5. Vista de noche y archivos de corte (pestaña 6 · Mapa y vista de noche, 15 min)

1. **Vista de noche**: carga una foto de tu taller o de una fachada, pon el letrero encima y elige un efecto. **Guardar imagen para el cliente (PNG)**.
2. **Archivos de corte (CNC / láser)**: guarda el DXF y ábrelo en Aspire.

> **Anota:** ¿la vista de noche le serviría a un cliente? ¿El DXF se abre en Aspire con la medida correcta?

---

## Paso 6. En el letrero: conectar y escanear (teléfono, 20 min)

1. Teléfono en el Wi-Fi del letrero (o el letrero en tu Wi-Fi). Inicio → dirección del letrero → **Conectar**.
2. Guarda el plan en el PC (archivo `.pfplan`) y pásalo al teléfono (WhatsApp o correo). En el teléfono: **Planificador** → abrir el plan → menú **⋮** → **Escanear este plan**. El escaneo ya sabe cuántos grupos y LED hay.

> **Anota:** ¿encontró todos los LED? ¿Hubo que repetir algún grupo?

---

## Paso 7. Un show de 30 segundos: Estudio (PC, 20 min)

1. Inicio → **Estudio Pixel Fox**.
2. Agrega una pista para el **Zorro** y otra para el **Texto**. Arrastra 2 o 3 efectos a cada una.
3. **Enviar al letrero**. Después: carpeta → **Exportar video**.

> **Anota:** ¿pudiste armarlo sin el manual? ¿Qué fue lo más difícil?

---

## Paso 8. Entregar el letrero (teléfono, 15 min)

Inicio → **Instalación y mantenimiento**:
1. **Prueba de instalación**: el letrero prende por colores y por grupos. Al final sale el **acta PDF**.
2. **Etiqueta del letrero (QR)**: imprímela al 100 %.
3. **Respaldo en un archivo**: **Guardar respaldo** (archivo `.pfbackup`).
4. Inicio → **Horario inteligente**: que prenda a la puesta de sol y apague a las 23:00.

> **Anota:** ¿se entienden estas pantallas? ¿El horario funcionó al día siguiente?

---

## Paso 9. El dueño del local (cuando encuentres a tu «víctima» 😀)

Inicio → **Modo cliente (PIN)**: elige 3 shows y un PIN. Dale el teléfono a otra persona sin explicarle nada.

> **Anota:** ¿qué hizo sola? ¿Dónde se trabó?

---

## Opcional (cuando quieras)

- **Texto en vivo**: para letreros de píxeles (texto que corre, hora, ofertas).
- **Pantalla al letrero** (PC): un video de YouTube en una ventana se ve en vivo en el letrero.
- **Mis letreros** y **Sincronizar letreros**: cuando tengas más de uno.
- **Argumento de venta**: la cotización dice cuánto ahorra el cliente frente a un neón de vidrio.

¡Gracias! Con tus notas arreglamos lo que falle antes de agregar cosas nuevas.
