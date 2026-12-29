# Manual de Pixel Fox (versión 0.41)

¿Primera vez o te perdiste con tantas novedades? Lee primero la **[Guía rápida para empezar](GUIA-RAPIDA-ES.md)** (2 páginas). Después, el **[Simulacro paso a paso](SIMULACRO-ES.md)**.

**Lo nuevo en 0.41 (tus mensajes del 29.12: zorro + árbol en una placa):**
- **Componentes | Timeline** arriba en el Estudio: **Componentes** abre *Placa y LED* dentro del Estudio (pines, cintas, matrices, micrófono, brillo y **relés**). **Timeline** vuelve al show tal como lo dejaste. Puedes ir y volver sin perder nada; después de *Guardar en la placa*, las pistas siguen en su parte aunque cambie el orden.
- **Relés** en *Placa y LED* / Componentes: escribe los pines (ej. *25, 26*) y marca si el módulo se enciende con LOW. Ya no hace falta la página de WLED.
- **Después de «Enviar al letrero»** el Estudio mira la placa unos 14 segundos y dice cuánta memoria le queda, si se reinició sola o si dejó de responder.
- **Letrero > Salud de la placa** (Estudio): memoria, Wi‑Fi, fuente y **por qué se reinició la última vez** (error, bajón de voltaje). En WLED > Info aparece la línea **Pixel Fox board** con lo mismo. **Firmware 0.41.**
- **Probar en el letrero** manda un cambio a la vez (antes muchos seguidos podían colgar la placa) y al detenerlo siempre vuelve el show.
- **Buscar** en la biblioteca del Estudio busca en **todas** las carpetas.
- **WLED «2D Configuration»**: si la placa es una sola matriz (tu árbol), ahora muestra lo mismo que Pixel Fox (esquina, vertical, zigzag).

**Lo nuevo en 0.40 (arreglos de tu prueba 0.39 con el árbol):**
- **La placa confirma lo guardado.** Después de **Guardar en la placa**, la app lee la placa otra vez: pin, cantidad de LED, matriz y mapa. Si todo calza dice **✓ La placa confirmó lo guardado** (por ejemplo *pin 2: 782 LED, matriz 23×34 por columnas*). Si algo no quedó, lo dice en rojo, punto por punto (§2c).
- **Probar el orden en el letrero** (en *Placa y LED*, antes de guardar): el letrero prende la **primera fila en rojo**, la **primera columna en verde** y el **LED 1 en blanco**. Si en tu árbol la fila roja sale vertical, elige **Por columnas** o cambia la esquina, y mira otra vez. Así se ve al tiro si el orden está bien.
- **Micrófono analógico MAX4466** (1 cable): en *Placa y LED* elige **Analógico MAX4466** y el pin de OUT (normal 34). Sólo en la ESP32 clásica, pines 32 a 39.
- **Buscar placas en la red** (pantalla principal, paso 2, y en el Estudio **Conectar a una placa…**): encuentra la placa aunque haya cambiado de dirección después de actualizar. **Para volver a conectar NO uses «Instalar en una placa nueva (USB)»**: eso borra la placa entera (Wi‑Fi, LED, matriz y mapa).
- **Estudio > Letrero**: muestra qué mapa recibió de la placa (LED, ancho × alto, grupos) y tiene **Leer el letrero otra vez**.

**Lo nuevo en 0.39 (tu prueba en el PC con una placa nueva):**
- **La pantalla de inicio tiene 5 pasos** y cada uno muestra siempre su número (antes el ✓ tapaba el número y parecía que faltaban el 3 y el 5): 1 Antes de fabricar, 2 **La placa: conectar, LED y brillo**, 3 Mapa, 4 Luces y show, 5 Entregar.
- **Placa y LED** (paso 2, §2c): todo de la placa en una pantalla. Para cada pin: tipo de LED, y sus partes en orden: **cintas** y **matrices** (ej. pin 2: LED 1–90 cinta, 91–200 matriz 10 × 11). Varias matrices, otro pin, el mapa para mover las partes, el **limitador de brillo** y los **pines del micrófono** con su nivel en vivo. Reemplaza «Tipo de LED» y «Matriz LED».
- **Placa nueva con brillo completo**: WLED trae un limitador de 0,85 A que dejaba la placa muy tenue. La instalación por USB 0.39 ya lo trae apagado y *Placa y LED* lo muestra (enciéndelo sólo si tu fuente es chica). Una placa que ya tenías: apágalo en *Placa y LED*.
- **Micrófono**: el PC no tiene micrófono, así que en la vista del PC y en «En vivo» los efectos de música se mueven con un **sonido de ejemplo** (por eso el medidor se movía en silencio). **Probar en el letrero** usa el micrófono de la placa y ahora muestra su nivel cada segundo: si dice 0 %, la placa no oye (cables o pines).
- **Imágenes**: Quieta, movimiento o Girar 90° también se cambian **después**, en el panel derecho del bloque de imagen.

**Lo nuevo en 0.38 (tu prueba 0.37 con el árbol):**
- **En vivo en el letrero** ya muestra todo el letrero también con más de 480 LED (antes en Windows se perdía una parte: tu árbol se veía solo hasta la columna 15).
- **El letrero ya no se queda pegado** al enviar shows seguidos: la placa suelta el show viejo antes de recibir el nuevo. **Necesita el firmware 0.38.**
- **Efectos con música más fuertes**: más brillo, y los golpes se detectan en los bajos, los medios o los agudos (antes sólo en los bajos). **Firmware 0.38.**
- **Probar en el letrero** (Estudio): haz clic en un efecto y toca este botón. El letrero lo toca con su micrófono y cada cambio de la derecha se ve al instante; ya no hay que enviar, escuchar y repetir (§7b, punto 9g).
- **Imágenes**: al importar eliges **Quieta** (la imagen entera, ajustada al letrero), un movimiento, o *como antes*; y **Girar 90°** si sale de lado. En el teléfono, *Mi imagen* también tiene **Girar 90°** y *Quieta* muestra la imagen entera (§7, §7b punto 8c).
- **Letreros de más de 300 LED**: imágenes y videos ya no salen borrosos (antes 2 o 3 LED compartían el mismo color).
- **Grabar pantalla**: el marco tiene un **borde naranjo grueso** y los botones **Grabar**, **Pausa / Seguir** y **Guardar** en el mismo marco (§7b, punto 9d).
- **Inicio** de un bloque llega hasta 30 segundos después del final del show (antes 10 minutos; eso podía congelar el programa).

**Lo nuevo en 0.37 (tu informe del Estudio):**
- **Pantalla principal en 7 pasos numerados**: planificar, poner el programa en la placa, conectar el letrero, tipo de LED, mapa, luces y show, entregar al cliente. Se sigue de arriba hacia abajo; los pasos listos llevan ✓ (§3).
- **Instalar por USB, todo en un lugar**: después de grabar la placa, en la misma pantalla escribes **tu Wi‑Fi**, el **tipo de LED**, la **cantidad** y el **pin**, y la app se conecta sola al letrero. Ya no hay que entrar a WLED (§2b).
- **Matriz LED (pantalla rectangular)**: escribes ancho × alto, la esquina donde empieza, filas o columnas, zigzag y el pin. Sola o **junto al letrero escaneado**, con su propia pista «Pantalla» en el Estudio (§19).
- **Estudio:**
  - **Mis imágenes**: la **x** ahora sí borra imágenes y grabaciones (Ctrl+Z las devuelve) (§7b, punto 8).
  - **Grabar pantalla con marco**: aparece un **marco que queda siempre encima**. Lo mueves y estiras sobre YouTube o tu reproductor; lo de adentro es lo que se graba. **Detener y guardar** corta antes (§7b, punto 9d).
  - **Abrir video**: eliges un archivo de video del PC, el inicio y los segundos, y se convierte en un clip sobre el mapa del letrero (§7b, punto 9e).
  - Carpeta **Música y sonido** en la biblioteca, con **4 efectos nuevos** que bailan con la música: *PF Sound pulse*, *PF Beat flash*, *PF Sound meter* y *PF Beat ripples* (§7b, punto 9f). Necesitan el firmware 0.37.
  - **Panel de la derecha más chico**: secciones que se abren y cierran (Efecto, Brillo y sonido, Tiempo), sin tanto desplazar.
- **Sobre «25 × 42 = 1050» en WLED**: es normal. WLED cuenta las casillas de la cuadrícula del mapa; los LED reales siguen siendo 190 y la app usa ese número.

**Lo nuevo en 0.36:**
- **Mi imagen**: en Mi show, **Agregar mi imagen** pone una foto o un dibujo del teléfono sobre el letrero y lo mueve (izquierda, derecha, arriba, abajo, acercar, girar o quieta), con velocidad y brillo. Se ve en el letrero mientras lo ajustas (§7).
- **Escaneo con luz**: si la barrita ☀ ya está abajo del todo y los LED todavía salen blancos, la app los baja sola un poco, para que los colores no se confundan (§4).
- El informe del escaneo ahora dice bien si la barrita oscurece la cámara (también en teléfonos que sólo bajan hasta −2, como el Samsung A34).

**Lo nuevo en 0.35:**
- **Firmware nuevo sobre WLED 16.0.1**: el mismo código de sonido que tu árbol de Navidad. **Después de actualizar, envía de nuevo tu show** (Estudio o Mi show), porque cambian los números de los efectos (§2).
- **Instalar en una placa nueva (USB)** desde el PC: borra y graba una ESP32 vacía, sin otros programas (§2b).
- **Tipo de LED**: WS2812B, WS2815, WS2811, GS8208, SK6812 RGBW, WS2805, APA102 y más, con orden de colores y pin (§2c). Más cintas y la ESP32-S3 en la biblioteca del Planificador.
- **Teléfono: Efectos y Mi show**: los efectos como cuadritos animados sobre TU letrero, por grupos, y Mi show como una lista simple (efecto + segundos) (§7).
- Placa **ESP32-S3**: firmware de prueba (`-esp32s3`).

**Lo nuevo en 0.34:**
- **Escaneo a color nuevo** (rojo, verde y azul): con la luz del taller encendida, en unas 8 fotos, con barrita de luz, contador de puntos, **Escanear sólo los que faltan**, **Completar huecos** y **Enviar informe del escaneo** (§4).

**Lo nuevo desde tu simulacro (0.32 y 0.33):**
- La app ya no muestra **1000 LED** al abrirla de nuevo: lee el número real (§4).
- **Borrar mapa** y **Prueba de instalación** funcionan bien (§4, §14).
- El **Planificador ya no envía el mapa** al letrero: el mapa real sale del escaneo (§12b).
- **Pintar** con zoom en el teléfono y en el PC (§7c).
- **🎤 Reacciona al sonido** en cada clip del Estudio, y **Grabar pantalla** como clip (§7b).
- El **Editor de show antiguo** quedó solo en el teléfono; en el PC se usa el Estudio (§7).

Pixel Fox convierte cualquier letrero con tira LED (WS2812B / WS2811) y un ESP32 en un letrero animado: el teléfono escanea dónde está cada LED y el ESP32 reproduce efectos que siguen la forma real del letrero (logo y letras), solo, sin teléfono.

**Resumen en 5 pasos:**
1. Instalar el firmware Pixel Fox en el ESP32 (una vez).
2. Instalar la app en el teléfono.
3. Escanear el letrero con la cámara y enviar el mapa.
4. (Solo letrero grande) escanear por grupos, uno a la vez.
5. Elegir efectos o armar un show, y guardarlo en el letrero.

---

## 1. Lo que necesitas

- ESP32 (ESP-WROOM-32) con la tira LED en un pin (por ejemplo GPIO 2).
- Fuente de poder adecuada (ver punto 9, límite de corriente).
- Teléfono Android (o PC con Windows para el editor).
- Opcional: micrófono INMP441 para efectos con música.

Todos los archivos están en: https://github.com/KaizenKuba/pixelfox-mapper/releases (la versión más nueva arriba).

| Archivo | Para qué |
|---|---|
| `pixelfox-wled-X-esp32.bin` | Firmware del ESP32 para actualizar por Wi-Fi (OTA) |
| `pixelfox-wled-X-esp32-usb.bin` | Firmware completo para una ESP32 vacía, por USB (§2b) |
| `pixelfox-wled-X-esp32s3.bin` / `-esp32s3-usb.bin` | Lo mismo para ESP32-S3 (prueba) |
| `pixelfox-mapper-X-android-arm64-small.apk` | App del teléfono |
| `pixelfox-mapper-X-windows.zip` | App para PC |

## 2. Firmware del ESP32

**Si el ESP32 ya tiene WLED** (como el tuyo):
1. Conecta el teléfono o el PC al Wi-Fi del letrero (`WLED-AP`) y abre `4.3.2.1` en el navegador.
2. **Config > Security & Updates > Manual OTA Update**.
3. Elige `pixelfox-wled-X-esp32.bin` y toca **Update**. Espera 1 minuto.
4. En **Info** debe aparecer la línea **Pixel Fox**.

El mapa y los ajustes se mantienen al actualizar.

**Desde 0.35 el firmware usa WLED 16.0.1** (antes 0.15). Es un salto grande, así que al pasar de 0.34 o anterior a 0.35:
1. **Primero el respaldo:** en la app, **Instalación y mantenimiento > Guardar respaldo** (§ respaldo). Así nada se pierde.
2. Actualiza por Wi-Fi como arriba.
3. Si la placa **no vuelve en 2 minutos** (no aparece el Wi-Fi `WLED-AP`), no pasa nada: conéctala por USB al PC y usa **Instalar en una placa nueva** (§2b). Después **Restaurar respaldo**.
- El mapa, el Wi-Fi y los ajustes se mantienen.
- Los **números de los efectos cambian**. La app arregla sola el show que arranca al encender cuando te conectas. Si aun así el show no parte, envíalo de nuevo (Estudio o Mi show > Enviar al letrero). Los presets que guardaste a mano en WLED pueden mostrar otro efecto: revísalos.
- El sonido usa el mismo código AudioReactive que WLED 16.0.1 (tu árbol). Pines del micrófono: SD 32, WS 15, SCK 14.

**Primera configuración (solo letreros nuevos):**
- En la app: **Placa y LED** (§2c): tipo de cinta, cintas y matrices de cada pin, brillo y micrófono.
- No configures 2D / matriz: la app lo hace sola al enviar el mapa.

### 2b. Instalar en una placa nueva por USB (PC con Windows, desde 0.35)

Para una ESP32 **vacía** (recién comprada) o que ya no arranca. Si el letrero funciona, actualiza por Wi-Fi como siempre.
1. Enchufa la placa al PC con un cable USB **de datos** (algunos cables solo cargan).
2. En la app del PC: **Instalar en una placa nueva (USB)**. Elige el puerto (COM…). Si no aparece ninguno, instala el driver CH340 o CP2102 (el chip USB de tu placa).
3. **Detectar placa**: dice si es ESP32 clásica o ESP32-S3 y cuánta memoria tiene. Una ESP8266 no sirve (no tiene memoria para el mapa, el sonido y los shows).
4. **Borrar e instalar**: la app descarga el firmware de esta versión, borra la placa y la graba (1–2 minutos).
5. **Desde 0.37, sigue en la misma pantalla: «2. Tu Wi‑Fi y tus LED».** Escribe el nombre y la clave de la Wi‑Fi del local (2,4 GHz), el nombre del letrero, el **tipo de LED**, la **cantidad de LED** y el **pin**, y toca **Guardar en la placa**. La Wi‑Fi va por el mismo cable USB; la placa contesta con su dirección y la app guarda los LED.
6. Cuando sale **¡Listo! El letrero está en 192.168.…**, toca **Conectar a este letrero**: la app vuelve a la pantalla principal ya conectada.

- **La placa ya tiene Pixel Fox** (solo quieres cambiarle la Wi‑Fi): toca **La placa ya tiene Pixel Fox: solo poner Wi‑Fi y LED**. Ahí «Poner también los LED» viene apagado, así los LED de la placa (y una matriz) se quedan como están.
- **Ya tiene Wi‑Fi: buscar su dirección**: pregunta la dirección por USB, sin cambiar nada.
- Si dice que no pudo entrar a la Wi‑Fi: revisa nombre y clave (las mayúsculas cuentan) y que sea de 2,4 GHz.
- Sin Wi‑Fi en el local: la placa crea su propio Wi‑Fi **WLED-AP** (clave `wled1234`). Conéctate y escribe `4.3.2.1` en la app.

Si dice que la placa no respondió: mantén apretado el botón **BOOT** de la placa, toca de nuevo **Borrar e instalar** y suéltalo cuando empiece a escribir.

### 2c. Placa y LED (desde 0.39)

Pantalla principal, paso 2 > **Placa y LED** (con el letrero conectado). Todo lo de la placa en un lugar:
- **Cada salida (pin)**: tipo de LED (WS2812B, **WS2815**, WS2811 12 V, GS8208, SK6812 RGBW, WS2805, APA102 y más), orden de colores (si pides rojo y sale verde, cambia GRB por RGB) y pin.
- **Las partes de esa salida, en el orden de la cinta**: **+ Cinta** (cuántos LED) y **+ Matriz** (ancho × alto, esquina donde empieza, por filas o columnas, zigzag). Cada parte muestra sus LED, por ejemplo *LED 91–346*. Puedes poner varias matrices y cintas en el mismo pin.
- **Otra salida (otro pin)** para una segunda cinta o pantalla.
- **Mapa del letrero** (a la derecha o arriba): cada color es una parte. **Arrastra** una parte para ponerla en su lugar. Las cintas escaneadas conservan la forma del escaneo; las no escaneadas se dibujan en línea (o **vertical**). En rojo: LED encima de otros.
- **Limitador de brillo**: apagado = brillo completo (usa una fuente del tamaño correcto: el Planificador la calcula). Encendido = escribe los amperes de tu fuente.
- **Micrófono**: **INMP441 (3 cables)** con pines SD, WS y SCK (normal 32, 15, 14), o **Analógico MAX4466 (1 cable)** con el pin OUT (normal 34, sólo ESP32 clásica). Abajo el **nivel en vivo**: habla o pon música, debe subir.
- **Probar el orden en el letrero** (desde 0.40): fila 1 en rojo, columna 1 en verde, LED 1 en blanco. Si no calza con tu letrero, cambia esquina, filas/columnas o zigzag; el letrero se actualiza al tiro. **Dejar de probar** cuando esté bien.

**Guardar en la placa**: la placa reinicia (unos segundos) y queda con el mapa nuevo. **Desde 0.40 la app lee la placa otra vez** y dice **✓ La placa confirmó lo guardado**, o en rojo qué no quedó (por ejemplo *la placa usa el pin 16, no el 2*). En ese caso toma una foto de la pantalla y mándamela. En el Estudio cada parte es una pista propia.

## 3. La app del teléfono

1. Instala el `.apk` (si Android avisa, "Instalar de todas formas").
2. Conecta el teléfono al Wi-Fi `WLED-AP`.
3. Abre la app, elige **ES**, toca **Conectar**.

**Desde 0.39 la pantalla principal va en 5 pasos numerados**, de arriba hacia abajo (los listos llevan ✓ al lado del número): 1 **Antes de fabricar** (Planificador), 2 **La placa: conectar, LED y brillo** (instalar por USB en el PC, dirección y Conectar, Mis letreros, **Placa y LED**), 3 **Mapa** (escanear las cintas con forma; las matrices van en *Placa y LED*), 4 **Luces y show** (Estudio, Pintar, Efectos, Texto en vivo, Pantalla al letrero), 5 **Entregar al cliente** (instalación, horario, modo cliente).

En esos pasos encuentras:
- **Escanear letrero**: crea el mapa con la cámara (también **por grupos**, para letreros grandes).
- **Efectos y Mi show**: solo en el teléfono (§7). En el PC se usa el **Estudio Pixel Fox** (§7b).
- **Pintar el letrero (LED por LED)**.
- **Efectos (PF + WLED, en el letrero)**: prueba cualquier efecto con colores y paletas.
- **Borrar mapa del letrero**: empieza de cero sin formatear el ESP32.
- **Demo**: prueba la app sin letrero.
- Más abajo: **Instalación y mantenimiento**, **Horario inteligente**, **Modo cliente (PIN)**, **Texto en vivo**, **Mis letreros** y, en el PC, **Planificador**, **Estudio** y **Pantalla al letrero**.

Al conectar, la app muestra el **número real de LED** del letrero (por ejemplo 190). Desde 0.32 ya no aparece el tamaño de la matriz 2D (como 1000).

## 4. Escanear un letrero

1. Escribe el número total de LEDs.
2. Pon el teléfono **fijo** (trípode o caja), en vertical, con todo el letrero en la imagen.
3. **Escaneo a color** (0.34, encendido de fábrica; interruptor *Escaneo a color (funciona con luz)* debajo del número de LEDs). Toca **Escanear con la cámara**:
    - El letrero se pone **todo verde** y ves la cámara en vivo.
    - Baja la **barrita ☀** de la derecha hasta que el taller se vea **negro** y solo queden los puntos verdes. Arriba dice **"Veo N puntos de 190"** y abajo un consejo ("baja la barrita", "¡Bien! Ya puedes escanear").
    - Si la barrita ya está abajo del todo y los puntos salen **blancos**, la app baja sola la luz de los LED en pasos (desde 0.36): espera un par de segundos hasta que diga "¡Bien!".
    - Toca **Escanear**: unas 8 fotos con los LED en rojo, verde y azul (cada LED dice su número con sus colores). Tarda unos 5 s.
4. Revisa el resultado: deben salir todos los LEDs (por ejemplo 190/190). Si faltan algunos:
    - **Escanear sólo los que faltan (N)**: sin mover el teléfono, escanea solo esos (y unos pocos ya encontrados para alinear). Los encontrados se quedan donde están.
    - **Completar huecos**: un LED que no se vio, entre dos encontrados, se pone en medio (anillo hueco en el dibujo). Viene encendido; apágalo si no lo quieres.
5. Toca **Enviar mapa al letrero**. El letrero se reinicia (espera 10 s y vuelve a conectar).
6. Si algo sale raro, toca **Enviar informe del escaneo**: es un archivo con las fotos del escaneo y los números (cuántos encontrados, si el teléfono se movió, si los LED salieron "quemados"). Mándalo por WhatsApp o correo y vemos exactamente qué pasó.

Con el interruptor apagado se usa el **escaneo blanco antiguo** (a oscuras, unas 18 fotos). Si el resultado sale mal: **Borrar mapa del letrero**, y escanea otra vez.

### 4b. Letrero grande: escanear por grupos (desde 0.12, mejorado en 0.13)

Si el letrero no cabe en una foto (letras de 1 metro o más), usa **Escanear por grupos (letrero grande)**. Se escanea un grupo a la vez, y si uno sale mal repites solo ese grupo, sin empezar de cero.

1. La app muestra el **total de LEDs**. Elige la **cantidad de grupos** con **−** / **+** (por ejemplo PIXEL FOX gigante = 9 grupos: el logo y cada letra). **Repartir los LEDs por igual** llena los números solo.
2. Escribe cada grupo **en el orden de la cinta**: nombre y cuántos LEDs esperas en ese grupo (por ejemplo `Logo` 400, `P` 120, `I` 60...). La suma debe ser igual al total.
3. Para cada grupo: acércate hasta que **ese grupo llene la pantalla** y toca **Escanear grupo**. Solo se encienden sus LEDs. Revisa "N de N LEDs encontrados", toca **Siguiente** (o **Repetir**).
4. **Foto de conjunto**: aléjate hasta ver **todo** el letrero (no hace falta ver cada LED) y toca **Tomar foto de conjunto**. Cada grupo se enciende solo un momento y la app ve dónde está.
5. **Unir**: la app pone cada grupo en su lugar. Si uno quedó corrido, elígelo y muévelo con las flechas o la lupa. Si a un grupo le faltan LEDs, elígelo y toca **Repetir este grupo**: escaneas solo ese y vuelves a esta pantalla. Toca **Unir y continuar** y luego **Enviar mapa al letrero**, como siempre.
6. Cada grupo queda guardado en el letrero (archivo `/pfgroups.json`): el Estudio del PC los carga solo, listos para darle un efecto a cada letra.

Letrero chico (como la muestra Pixel Fox): basta el escaneo normal, todo cabe en una foto.

Consejo: el teléfono puede moverse entre grupo y grupo, pero en la foto de conjunto déjalo quieto.

## 5. Dos zonas para algunos efectos PF (`textFrom`)

Solo algunos efectos Pixel Fox del ESP32 (por ejemplo *PF Spell*, *PF Logo wink*) dividen el letrero en dos zonas. El Estudio no las usa: ahí cada pista ilumina el grupo de LED que tú eliges.

- En WLED: **Config > Usermods > PixelFox > textFrom** = número del primer LED del texto (cuenta desde 0).
- Ejemplo del letrero PIXEL FOX: zorro = LEDs 0 a 115, texto empieza en **116**.
- Letrero sin texto, o si no sabes: deja **0** (adivina: la parte de abajo es texto).

## 6. Efectos

Hay **27 efectos Pixel Fox** (empiezan con **PF**) y unos 180 efectos normales de WLED. Los PF siguen la forma real del letrero.

| Efecto | Qué hace |
|---|---|
| PF Auto show | Pasa por muchos efectos PF con fundidos |
| PF Neon on | Se enciende parte por parte como un neón |
| PF Shape chase / Typewriter | Las partes se encienden una tras otra |
| PF Spell | Deletrea el texto letra por letra |
| PF Logo wink | El logo parpadea o guiña |
| PF Logo & text | Logo cálido que respira, texto con brillo que pasa |
| PF Outline scan | Dibuja el contorno de cada parte |
| PF Trace | Cometas que recorren cada contorno |
| PF Rainbow parts | Cada parte de un color, los colores giran |
| PF Fire, Plasma, Aurora, Sweep, Radar, Ripples, Shockwave, Glitter, Heartbeat, Glitch | Fondos animados |
| PF Rain, Snow, Fireworks, Lightning | Lluvia, nieve, fuegos artificiales, rayos |
| PF Chile | Bandera chilena ondeando |
| PF Neon classic | Neón de noche: tubos fijos con zumbido, una letra "rota" que titila (Intensidad = cuánto titila) |
| PF Neon breathe | Neón que respira lento (Intensidad = la respiración recorre el letrero) |
| PF Sound shapes, PF Music heart | Reaccionan a la música (micrófono) |

### Ajustes de cada efecto PF (en WLED, pestaña Effects)

| Control | Qué hace |
|---|---|
| Speed | Velocidad |
| Intensity (o Amount, Sensitivity...) | Cantidad, sensibilidad o frecuencia, según el efecto |
| Color shift | Gira todos los colores del efecto |
| Size | Efecto más grande o más pequeño |
| Zone logo - all - text | Izquierda = solo logo, centro = todo, derecha = solo texto |
| Mirror | Cambia izquierda y derecha |
| Reverse | El efecto corre al revés |

### Colores y paletas

- Paleta **Default**: el efecto usa sus propios colores.
- Cualquier otra paleta (Rainbow, Lava, Ocean...): el efecto se pinta con esa paleta.
- Para usar **tus propios colores**: elige el color en la rueda de colores de WLED (Color 1, 2 y 3) y la paleta **"\* Color 1"**, **"\* Colors 1&2"** o **"\* Color Gradient"**.
- En la app: si tocas un color en un efecto PF con paleta Default, la app cambia sola a "\* Color 1".

## 7. Efectos y Mi show (teléfono, desde 0.35)

**Efectos**: cada efecto es un cuadrito que se mueve **sobre tu letrero** (con el mapa del escaneo), igual que en el ESP32, porque usa el mismo programa. Están por grupos: Movimiento, Fuego y clima, Brillos y fiesta, Neón y Música (🎤 = reacciona al micrófono).
- **Toca un cuadrito**: el letrero muestra ese efecto al tiro, en todo el letrero y con sus colores propios, igual que en el cuadrito (desde 0.35.1).
- **+** : lo agrega a Mi show.

**Mi show**: una lista simple.
1. Cada fila es un efecto con sus segundos (− / +). Arrastra las filas para cambiar el orden; el tacho las quita.
2. **Toca la fila (o ⚙)**: velocidad, intensidad, brillo, cambio de color, tamaño, espejo y al revés, los mismos ajustes de los efectos PF en WLED. Mientras los mueves lo ves en el letrero. «Volver a lo normal» los deja como venían.
3. **Agregar mi imagen** (desde 0.36): elige una foto o un dibujo del teléfono (JPG, PNG…). La imagen cubre el letrero como un papel tapiz, cortada a su forma, y se mueve: **← Izquierda, Derecha →, ↑ Arriba, ↓ Abajo, Acercar, Girar o Quieta**. Ajusta **velocidad** (cuántas vueltas da), **brillo** y **al revés**. Mientras el ajuste está abierto, la ves moverse en el letrero. Desde 0.38, **Quieta** muestra la imagen **entera** ajustada al letrero (no cortada), y **Girar 90°** la gira si sale de lado. Para las imágenes el letrero necesita su mapa (escanéalo antes). Las imágenes simples y con colores fuertes se ven mejor: el letrero tiene pocos puntos.
4. Abajo ves cuánto dura el show completo.
5. **Enviar al letrero**: el show queda guardado en el ESP32 y se repite solo, también después de un corte de luz. Entre efecto y efecto hay un cambio suave.

Mi show se guarda en el teléfono: puedes cerrar la app y seguir después.

### 7a. Editor de línea de tiempo (antiguo)

Sigue en el teléfono, más abajo, para los **shows de temporada** (Fiestas Patrias, Navidad…). En el PC los shows se hacen en el **Estudio** (§7b).


1. **Efectos listos**: toca el botón de estrellas (arriba a la derecha) para cargar un show de temporada: Fiestas Patrias, Navidad, Año Nuevo, Halloween, San Valentín, Fiesta (con música).
2. **Agregar paso**: elige el efecto, el tiempo (segundos), el fundido, el brillo, la velocidad, el color y la paleta.
3. **Probar en el letrero**: muestra ese paso al tiro.
4. Arrastra los pasos para cambiar el orden. Menú de cada paso: duplicar o borrar. Máximo 40 pasos.
5. **Iniciar al encender**: el show arranca solo cuando se enciende el letrero.
6. **Guardar en el letrero y reproducir**: el show queda guardado en el ESP32 y se repite, también después de un corte de luz. El teléfono ya no hace falta.

## 7b. Estudio Pixel Fox (en el PC)

1. **Firmware 0.9** en el ESP32 (trae el efecto nuevo *PF Studio show*).
2. En el teléfono, escanea el letrero y pulsa **Enviar mapa al letrero**: ahora también guarda una foto del letrero para el PC.
3. En el PC (Windows): descomprime `pixelfox-mapper-0.9.0-windows.zip`, abre `pixelfox_mapper.exe`, conéctate al Wi-Fi del letrero, escribe la dirección (4.3.2.1) y pulsa **Conectar**, luego **Estudio Pixel Fox**. Sin conexión abre con el zorro demo.
4. **Izquierda**: efectos (cada uno dibujado como una tira de colores), colores y **Mis imágenes** (botón *Importar imagen*: PNG, BMP, JPG o GIF).
5. **Arrastra** un efecto, color o imagen a una **pista**. Un show nuevo empieza con dos pistas: **Salidas** arriba (relés: humo, luces...) y **Todos los LED**. Tú agregas las pistas que necesites, cada una con el **grupo de LED** que debe iluminar (una letra, una figura, el borde...). Las pistas de arriba se ven encima de las de abajo. Toca el nombre de una pista para renombrarla, elegir su grupo o agregar / borrar pistas. El ojo oculta una pista.
6. **Mueve** un bloque con el ratón (también a otra pista) y **estira sus bordes** para cambiar la duración. Se pega a los bordes de otros bloques.
7. Haz **clic** en un bloque: a la derecha (desde 0.37 en secciones que se abren y cierran: *Efecto / Imagen / Color*, *Brillo y sonido* y *Tiempo, entrada y salida*) cambias inicio, duración, aparecer / desaparecer, brillo, velocidad, cantidad, tamaño, cambiar color, espejo, al revés, **Mis colores** (A → B) y **Sumar luz** (las partes negras dejan ver las pistas de abajo).
8. **Mis imágenes** (desde 0.9.2): cada imagen importada se guarda en el PC (`%APPDATA%\PixelFox\Biblioteca`) y aparece siempre, también al abrir el Estudio de nuevo o en otro show. La **x** la borra (imágenes y grabaciones; desde 0.37 se borra de verdad, también del PC). **Ctrl+Z** la devuelve. En un bloque de imagen tienes **Velocidad**, **Repetir**, **Al revés**, **Cambiar color**, **Mis colores** (A y B), **Dirección**, **Ángulo**, **Tamaño**, **Posición**, **Espejo** y **Mover**.
8c. **Importar imagen** (desde 0.38): después de elegir el archivo, el programa pregunta **¿Cómo uso esta imagen?** **Quieta** muestra la imagen **entera**, ajustada al letrero (lo que sobra queda apagado). Los movimientos (izquierda, derecha, arriba, abajo, acercar, girar) llenan todo el letrero, igual que *Mi imagen* en el teléfono. **Como antes: cada fila = un LED** es para imágenes hechas a propósito (ver 8b). **Girar 90°** gira la imagen (una bandera horizontal en un letrero alto). La vista previa muestra cómo queda en tus LED.
8b. **Imágenes**: cada fila = un LED en el orden de la cinta, cada columna = un momento; el programa ajusta el tamaño. Con *Imagen sobre el letrero* la imagen se ve encima del letrero y avanza de izquierda a derecha (ideal para un banner ancho).
9. **Espacio** = reproducir / pausa, **Supr** = borrar bloque, **Ctrl+Z / Ctrl+Y** = deshacer / rehacer, **Ctrl+D** = duplicar, **Ctrl+S** = guardar. *Simular música* hace como si sonara música, solo en la vista previa, para ver los clips con sonido. *Ver en el letrero en vivo* muestra el show en el letrero mientras editas.
9b. **Dirección** (desde 0.9.1): en un bloque de imagen (filas = LEDs) o de color con *Degradado A → B* eliges cómo se reparte sobre el letrero: *Secuencial* (orden de la cinta), *Horizontal X*, *Vertical Y*, *Circular* (desde el centro hacia afuera) o *Angular* (gira como un reloj). *Posición* lo corre, y *Mover* lo anima: *Avanzar* (diente de sierra), *Ida y vuelta*, *Ola* o *Temblor* (wiggle), con *Ritmo* = vueltas por segundo. En Horizontal / Vertical, *Ángulo* inclina la dirección; *Tamaño* estira o repite la imagen; *Espejo* la refleja desde el centro.
9c. **🎤 Reacciona al sonido** (desde 0.33): en el panel de cualquier clip (efecto, imagen, color, pintura o diseño), activa este interruptor. El clip se **apaga en silencio y se enciende con la música** del micrófono del letrero, con los mismos números que el GEQ de WLED. En la línea de tiempo el clip lleva un 🎤. Sin micrófono el clip se ve normal. **Necesita el firmware 0.33** en el letrero: con uno anterior el clip se mueve raro.
9d. **Grabar pantalla** (desde 0.33, carpeta *Mis imágenes*; **marco desde 0.37**): pon en la pantalla del PC un video, un GIF o una animación. Apaga **Toda la pantalla**: aparece un **marco que queda siempre encima** de todo. Muévelo por su barra de arriba y estíralo por los bordes sobre el video; por dentro se ve el video y puedes darle play. Elige los **segundos** (2 a 40) y un nombre, y pulsa **Grabar**. **Detener y guardar** termina antes. Desde 0.38 el marco tiene un **borde naranjo grueso** y arriba los botones **● Grabar** (empieza al tiro, sin cuenta atrás), **❚❚ Pausa / ▶ Seguir** (lo pausado no se graba) y **■ Guardar**: no hace falta volver al programa. Si cierras el marco, **Mostrar el marco** lo trae de nuevo. Tienes 5 segundos para dejar listo el video; después graba solo. Queda como imagen en *Mis imágenes* y como clip en la línea de tiempo (en una pista de todo el letrero). Se repite como cualquier clip, va en el show y se guarda en el letrero con **Enviar al letrero**: funciona sin el PC.
9e. **Abrir video** (desde 0.37, carpeta *Mis imágenes*): elige un archivo de video del PC (MP4, MOV, AVI, MKV, WEBM…). Mueve **Inicio** y **Segundos** (hasta 40) y mira cómo se ve sobre tus LED. **Llenar el letrero** recorta el video para usar todo el letrero; **Video entero** lo muestra completo con bordes negros. **Guardar en Mis imágenes** lo deja como clip en la línea de tiempo. Funciona igual que una grabación: va en el show y el letrero lo repite solo.
9f. **Música y sonido** (desde 0.37): carpeta de la biblioteca con los efectos que bailan con el micrófono del letrero. Nuevos: **PF Sound pulse** (todo el letrero respira con la música), **PF Beat flash** (cada golpe da otro color a cada parte), **PF Sound meter** (la luz sube desde abajo, verde-amarillo-rojo) y **PF Beat ripples** (cada golpe lanza un anillo de color). *Cantidad* = sensibilidad. Sin micrófono llevan un ritmo propio de 120 por minuto. Además, cualquier bloque puede reaccionar con **🎤 Reacciona al sonido**.
9g. **Probar en el letrero** (desde 0.38): haz clic en un bloque de efecto PF (por ejemplo de *Música y sonido*) y toca **Probar en el letrero** arriba del panel. El letrero toca ese efecto con **su micrófono de verdad**, y cada cambio (velocidad, sensibilidad, tamaño, color) se ve al instante. Cuando te guste, **Dejar de probar** (el letrero vuelve a tu show) y **Enviar al letrero**. Necesita el letrero conectado.
10. **Guardar**: el proyecto queda en un archivo `.pfstudio` (con imágenes y mapa), para abrirlo después o en otro PC.
11. **Enviar al letrero**: el ESP32 guarda el show (`/pfstudio.bin`), lo pone como inicio al encender y lo repite solo, también después de un corte de luz. El PC ya no hace falta.

### 7c. Pintar a mano (desde 0.10)

**En el PC (Estudio):** arrastra **Pintura a mano (LED por LED)** (sección *Colores*) a una pista. Con el bloque seleccionado, aparece una barra sobre el letrero:
- **Pincel**: pinta los LEDs bajo el ratón. El tamaño se cambia con el deslizador.
- **Rellenar parte**: un clic pinta una parte entera (una letra o una forma).
- **Borrador**: quita la pintura; esos LEDs dejan ver las pistas de abajo.
- **Pintar todo** / **Borrar pintura**: todos los LEDs de la zona de la pista.
- El cuadrado de color elige el color del pincel.

**Zoom en el PC** (desde 0.33): la **rueda del mouse** acerca o aleja donde está el puntero; arriba a la derecha están **+**, **−** y **ver todo**, y aparecen barras para moverte cuando hay zoom.

Cada pintura es un bloque normal: lo mueves, lo estiras, le pones aparecer / desaparecer. Varias pinturas seguidas con fundido = una animación. Solo se ven los LEDs del grupo de la pista.

**En el teléfono:** botón **Pintar el letrero (LED por LED)**. Pintas con el dedo y el letrero lo muestra en vivo. *Todo*, *Logo* y *Texto* rellenan esa zona. Con la **lupa** (desde 0.32) mueves y agrandas el dibujo con dos dedos; al volver al pincel, pinta más fino para tocar un solo LED. **Guardar en el letrero** (icono arriba a la derecha) deja la pintura fija en el letrero, también después de un corte de luz (reemplaza el show del Estudio guardado en el letrero).

### 7f. Diseñador de efectos y biblioteca (desde 0.11)

**Biblioteca** (arriba a la izquierda): elige la carpeta y escribe en *Buscar* para filtrar.
- **Efectos Pixel Fox**: los 27 efectos PF.
- **Colores**: color fijo / degradado y 24 colores y degradados listos.
- **Efectos**: 83 efectos hechos con el diseñador (rayas, cometas, chispas, estrellas, fuego, agua, estroboscopio, barridos...).
- **Ocasiones y tienda**: 16 diseños listos para Navidad, Año Nuevo, Fiestas Patrias, San Valentín, Día de la Madre, Halloween, Black Friday, Cyber Day, Carnaval y mensajes de tienda (Abierto, Cerrado, Oferta).
- **Mis efectos**: los que tú guardas.
- **Mis imágenes** y **Pintura y relés**.

**Diseñar un efecto**: arrastra **Nuevo diseño** (o cualquier efecto de *Colores* / *Efectos*) a una pista y haz clic en el bloque. A la derecha:
- **Colores**: hasta 8. Clic en un círculo = cambiarlo; **+** / **−** agregan o quitan; clic derecho quita ese color.
- **Los colores**: *varían sobre el letrero*, *cambian con el tiempo*, *uno por cada onda* o *al azar*. **Cortes duros** = sin mezclar. **Cambio de color** = qué tan rápido cambian. **Fondo de color** en vez de negro.
- **Forma de onda**: *Lleno*, *Lanza*, *Triángulo*, *Ola suave*, *Barras*, *Cometa*, *Chispas*, *Estrellas*, *Nubes / fuego*, *Estroboscopio*. **Repetir** = cuántas ondas caben en el letrero; **Ancho / Cola / Cuántos**; **Espacio** = oscuro entre ondas; **Azar**; **Rapidez** (chispas, estrellas, nubes, estrobo); **Respirar** = el brillo sube y baja.
- **Dirección y movimiento**: igual que en las imágenes (Secuencial, X, Y, Circular, Angular, Ángulo, Tamaño, Posición, Espejo, Mover y Ritmo).
- **Guardar como mi efecto**: le pones un nombre y queda en *Mis efectos* (archivo `%APPDATA%\PixelFox\MisEfectos.json`, cópialo para llevarlos a otro PC).

Un diseño ocupa solo 48 bytes en el ESP32: puedes usar todos los que quieras en un show (las imágenes ocupan mucho más).

**Entrada / Salida** (todos los bloques): cómo aparece y desaparece durante *Aparecer* / *Desaparecer*: *Fundido*, *Barrido* (en la dirección del bloque), *Desde el centro* o *Punto a punto*. Necesita el firmware 0.11; con uno anterior se ve como fundido.

### 7g. Grupos de LEDs (desde 0.12)

Un **grupo** es una parte del letrero: los ojos, las orejas, una letra, el borde... Cada pista ilumina un grupo con su propio efecto, para cualquier letrero.

1. Botón **Grupos** arriba. A la derecha: **Nuevo grupo**.
2. Elige los LEDs sobre el letrero:
   - **Pieza**: clic en una letra o forma, entra entera (otro clic la quita).
   - **Lazo**: dibuja con el ratón alrededor de los LEDs.
   - **Quitar**: clic o lazo para sacar LEDs.
   - **Números de LED**: escribe por ejemplo `0-115, 200, 230-240` y Enter.
3. Ponle nombre y color, y toca **Pista para este grupo**: aparece una pista arriba solo para él. Arrastra efectos a esa pista.
4. También puedes cambiar lo que ilumina cualquier pista: clic en el nombre de la pista > **Ilumina**: *Todos los LED* o un grupo.
5. Hasta 24 grupos por show. Si escaneaste por partes, los grupos ya vienen hechos.

### 7h. Más cómodo (desde 0.12)

- **Aspecto nuevo**: claro, como en Mac (maqueta A). Botón de la luna arriba = modo oscuro (se recuerda).
- **Favoritos**: la estrella ★ en cada efecto lo guarda en la carpeta **Favoritos**.
- **Imán**: junto a *Simular música*: 0,1 s, 1 s o **al ritmo** (escribe los BPM de tu canción). Los bloques se pegan a esa cuadrícula.
- **Copiar y pegar**: Ctrl+C copia el bloque elegido, Ctrl+V lo pega donde está el cursor de tiempo. Ctrl+D duplica.

### 7d. Relés: motores, válvulas, luces (desde 0.10)

1. Conecta un **módulo de relé con optoacoplador** a un pin libre del ESP32 (por ejemplo 4, 16, 17, 18, 19, 21, 22 o 23; no uses 32, 15 y 14 del micrófono). Nunca conectes un motor o una válvula directo al pin (da solo 3,3 V y muy poca corriente).
2. En WLED: **Config > Usermods > PixelFox > relayPins**: escribe el GPIO de cada relé (relé 1 a 8, -1 = sin usar). Marca **relayActiveLow** si tu módulo se enciende con LOW (la mayoría de las placas de relé azules). Guarda.
3. En el Estudio, carpeta **Pintura y relés**: arrastra **Relé 1…8** (o haz clic: se pone donde está el cursor de tiempo). Los relés van en su **propia pista "Salidas"** (arriba desde 0.13) (una fila por relé), así que se encienden **en cualquier momento**, también en medio de un efecto: humo, neblina, luces... El relé está **ENCENDIDO** mientras dura el bloque (puede ser un pulso corto de 0,1 s) y apagado fuera de él. Arrastra el bloque arriba / abajo para cambiar de relé. En la vista previa, las lámparas **R1…R8** muestran cuándo se encienden.
4. Los relés solo siguen el show mientras corre *PF Studio show*. Con otro efecto o con la luz apagada, quedan apagados.
5. En la página **Info** de WLED, la línea *Pixel Fox relays* muestra los pines y si cada relé está ON / off.

### 7e. Más salidas de LEDs y entradas (ya en WLED)

- **Varias salidas de LEDs**: WLED Config > LED Preferences > botón **+**: otra salida con su GPIO y su número de LEDs. Recomendamos hasta 8. Después de cambiar las salidas, escanea de nuevo (el orden de LEDs es salida 1, salida 2, ...) y revisa *Primer LED del texto*.
- **Entradas**: Config > LED Preferences > **Buttons**: botón, interruptor, sensor de movimiento PIR, sensor táctil o potenciómetro analógico. Cada uno puede lanzar un preset (efecto o show) o cambiar el brillo.

### 7f. Exportar video del show (para el cliente y redes)

En el Estudio: **carpeta → Exportar video (GIF / MP4)…**. Elige la duración (5 a 30 s) y el formato:
- **MP4**: liviano y nítido, para WhatsApp, Instagram o Facebook. Necesita **ffmpeg** en el PC (una vez: abre *Terminal* y escribe `winget install ffmpeg`, luego abre el Estudio otra vez).
- **GIF**: funciona siempre, sin instalar nada; pesa más.

El video muestra el letrero con su brillo, sobre la foto del escaneo (oscurecida, como de noche) o sobre fondo negro.

## 8. Micrófono (efectos con música)

**Conexión del INMP441:**

| INMP441 | ESP32 |
|---|---|
| VDD | 3.3V (no 5V) |
| GND | GND |
| L/R | GND (obligatorio, no dejar suelto) |
| SD | GPIO 32 |
| WS | GPIO 15 |
| SCK | GPIO 14 |

**Importante:** el agujero del micrófono está en el lado de la placa **sin componentes**. No lo pegues contra el letrero ni lo tapes con cinta o silicona: déjalo mirando hacia afuera, hacia el sonido.

**Ajustes** (Config > Usermods > AudioReactive), los recomendados de WLED:
- Enabled: sí. Type: Generic I2S. Pines SD 32 / WS 15 / SCK 14, MCLK unused (los estándar de WLED). **Los pines de la configuración tienen que ser exactamente los GPIO donde están soldados los cables**; si no, el micrófono no recibe reloj y no entrega sonido.
- Prueba rápida: abre **4.3.2.1/pfmic** con música fuerte: la línea azul debe pasar de 300 y el cuadro debe ponerse verde.
- **AGC: Normal** (ajusta solo el volumen).
- **Squelch: 10** (silencia el ruido de fondo).
- **Gain: 60**.

**Prueba:** pon música, abre **Info** y toca **Refresh** varias veces (la página no se actualiza sola).
- "Audio Source: I2S digital - peak ..%" y "Pixel Fox mic: level" que sube con la música: funciona.
- "I2S digital - quiet" con música alta: el micrófono casi no escucha. Revisa el agujero del micrófono, L/R a GND, y sube Gain (hasta 150).
- Desde 0.9.1 hay otra línea, **"Pixel Fox sound in effects: ..% light, beats N"**: es lo que los efectos PF reciben (0 % = el letrero queda oscuro) y cuántos golpes encontró. Con música debe subir; si no, mándanos una foto de Info.
- Destellos con "peak 100 %" en silencio: cable suelto o largo en SD/WS/SCK. Cables cortos y firmes.

Efectos con música: **PF Sound shapes** (como el GEQ de WLED, pero con las partes del letrero: 16 columnas de izquierda (graves) a derecha (agudos); en cada columna la barra sube desde abajo según el volumen de esa frecuencia y cada parte que alcanza se enciende entera) y **PF Music heart** (late con el ritmo). Su deslizador **Sensitivity** ajusta la sensibilidad. También los efectos de WLED con nota musical.

## 9. Límite de corriente (proteger la fuente)

**Config > LED Preferences**:
- Marca **Enable automatic brightness limiter**.
- **Maximum PSU Current** = corriente de la fuente en mA menos 20 % (fuente de 5 A: 4000).

Cada LED WS2812B usa hasta 60 mA en blanco total: 190 LEDs = 11 A al máximo. El limitador baja el brillo solo para no pasarse.

## 10. Letrero nuevo: lista rápida

1. Instalar firmware (punto 2) y configurar número de LEDs.
2. Conectar la app, escanear, enviar mapa (punto 4).
3. `textFrom` (punto 5).
4. Límite de corriente (punto 9).
5. Cargar un show listo o armar uno, con **Iniciar al encender** (punto 7).

## 12. Planificador: materiales, cotización y guía de armado (PC)

En la app de Windows: **Planificador: materiales, cotización y armado**. Sirve para el letrero ANTES de comprar nada.

**Paso a paso**
1. **1 · Letrero**: nombre, cliente, tamaño. Luego los **grupos en el orden del cable de datos** (el logo, cada letra, una línea de neón…). Para cada grupo eliges la luz (cinta, neón, módulos) y:
   - **Contorno**: los metros de cinta por el borde.
   - **Relleno**: la cinta va **por dentro** de la forma, en **columnas** cada *X* cm (3 cm por defecto al importar un dibujo), alumbrando hacia adelante por el recorte de la tapa. Con dibujo, el programa mide las columnas reales de cada forma (una forma angosta lleva una sola columna al centro; los huecos, como el centro de una O, quedan sin cinta). Sin dibujo usa área (m²) / separación.
   - **Unidades**: cantidad de módulos.
   - **Copias**: el mismo grupo repetido (por ejemplo, 2 caras iguales).
   O usa **Importar logo SVG o DXF**: exporta el logo desde Illustrator (*Archivo > Exportar > SVG*, textos convertidos a contornos) o desde Aspire (*Archivo > Exportar vectores > DXF*), escribe el **ancho real** del letrero y la app mide cada letra. El DXF ya viene en milímetros, así que el ancho sale solo; explota los bloques y convierte los textos a curvas antes de exportar. *Unir las que se tocan* junta las piezas de un mismo dibujo; también puedes marcar partes y unirlas, renombrarlas u ocultarlas.
2. Abajo, **Materiales y extras** (PVC, acrílico, film, instalación, traslado…) y **Electrónica**: controlador (automático = el más barato que sirve), micrófono, reloj, conectores, caja, relés extra, brillo máximo, distancias de cables y caída de voltaje.
3. **2 · Resultado**: avisos, esquema (salidas de datos con sus grupos, fuentes con sus inyecciones y fusibles) y consumo de luz al mes.
4. **3 · Compras**: lista separada por proveedor (Local, AliExpress…), con rollos/bolsas completos y costo. Botón **Lista de compra PDF**.
5. **4 · Cotización**: margen, valor hora, horas de trabajo, diseño, IVA, validez, moneda. Muestra tu ganancia. Botón **Cotización PDF** (con tu logo: **Mi empresa**).
6. **5 · Guía de armado**: pasos con tablas: qué cinta va en cada grupo y su número en WLED, saltos, controlador y pines, fuentes, dónde conectar cada inyección, cable, fusible, módulos (micrófono, reloj, relés), configuración de WLED, escaneo por grupos y prueba final. Botón **Guía de armado PDF**.

**Reglas que usa** (todas se cambian en el plan o en la biblioteca): fuentes al 80 % como máximo; una inyección de corriente cada *X* metros de cinta (dato de cada cinta); cable de poder elegido para 3 % de caída y para aguantar su fusible; fusible = 1,25 × corriente; máximo 800 píxeles por salida de datos (~40 cuadros por segundo) y un solo voltaje por salida.

**Biblioteca de componentes** (botón **Biblioteca**): todos los productos con precio, dónde se compran y sus datos técnicos. Puedes **agregar** (por ejemplo una cinta nueva que salga en 6 meses), **duplicar**, **editar** y **borrar**. Lo tuyo queda marcado con ★ y se guarda en `%APPDATA%\PixelFox\Componentes.json`. **Exportar / Importar CSV** abre la lista en Excel para cambiar muchos precios de una vez. El campo **Uso automático** dice para qué lo usa el planificador (cable de poder, fusible, micrófono…): siempre elige el más barato de cada uso.

**Del plan al letrero**: guarda el plan (`.pfplan`), ábrelo en el teléfono conectado al letrero y pulsa **Escanear este plan**: el escaneo por grupos empieza con los grupos y LEDs del plan.

### 12a. Dibujar la cinta (desde 0.29)

En cada grupo de cinta, botón **Dibujar la cinta**. Ves tu dibujo y pones la cinta tal como la armarías. **Tú decides** cuántas cintas van y por dónde (desde 0.31): el programa solo cuenta LED, cortes, soldaduras y cable, y te avisa si algo no cuadra.

- **Sugerir cintas (opcional)** (antes *Proponer cintas*): si quieres un punto de partida, el programa pone la cinta dentro de cada forma. Con *Según la forma* (desde 0.30) una pieza delgada o una letra lleva **una cinta por el centro del trazo** (da la vuelta en la O, dejando el espacio para soldar), y una pieza ancha lleva **cintas paralelas a lo largo** de su lado largo. También: *Por el centro del trazo*, *Paralelas, a lo largo*, *Vertical* u *Horizontal*. La punta de la cinta llega hasta el margen del recorte; el espacio para soldar queda donde la cinta se corta dentro de una forma.
- **A mano**: haz clic donde va la cinta; clic derecho o Enter termina la línea; Retroceso deshace; la rueda del ratón hace zoom. En una esquina cerrada la cinta se corta y se une con un cable.
- Ajustes: **entre cintas** (centro a centro, p. ej. 3 cm), **margen al borde del recorte** (desde 0.31 es 0 por defecto: la cinta puede pasar un poco el borde sin problema), **espacio para soldar en cada corte** (15 mm por lado = 3 cm entre dos trozos) y **mínimo de LED por trozo**.
- El ancho de la cinta y la distancia entre LED salen de la **Biblioteca** (*Ancho de la cinta*, *Píxeles por metro*). Se dibuja a su ancho real y con cada LED.
- A la derecha, en vivo: LED, metros de cinta, trozos, **uniones con cable**, **puntos de soldadura** y metros de cable. Avisos en rojo: LED a más de 5 mm fuera del recorte (unos milímetros afuera no importan), cintas que se tocan, formas sin cinta, trozos más cortos que un LED.
- **Menos cable** ordena y da vuelta los trozos para que el cable entre ellos sea el más corto. El círculo verde es donde entra el cable de datos.

Al **Guardar**, la cinta dibujada manda: la cuenta de LED, la cotización y la ruta de la guía de armado salen de ella. El mapa real del letrero sale después del **escaneo** con el teléfono.

### 12a2. Importar solo las formas con LED (desde 0.30)

Al **Importar logo SVG o DXF**, si el archivo tiene líneas de varios colores (por ejemplo verde = formas con LED, rojo = corte, azul = tira de separación), aparecen los **Colores de línea**. Toca el color de las formas con LED: el primer toque deja solo ese color; los siguientes agregan o quitan colores. **Unir formas cercanas** junta en un grupo las piezas a menos de 2 cm (el zorro de muchas piezas queda en un grupo, el texto en otro).

**Letrero sándwich (desde 0.31)**: debajo de los colores elige el **color de la línea de corte** (rojo) y el **color de la guía de la tira 30 mm** (azul). El programa toma el contorno de corte más grande como tamaño del tablero y suma, **como referencia** para la cotización: **PVC 5 mm** × 2 (base + frente), **Tira de PVC 30 mm (separador)** con el largo de la línea guía y **Film backlit** del tamaño del frente. Aparecen en *Otros ítems* del plan; revisa las cantidades y cambia el precio de la tira en la **Biblioteca**.

### 12b. Mapa sin escanear, vista de noche y archivos de corte (pestaña 6)

Funciona con los grupos que vienen de **Importar logo SVG o DXF** (el programa guarda el dibujo de cada grupo).

- **Mapa sin escanear**: cada LED queda en su lugar según el dibujo. En **contorno** la cinta sigue la línea del SVG en su orden y sentido; en **relleno** va en columnas dentro de cada forma, de izquierda a derecha, bajando y subiendo en zigzag, cada *X* cm; los **módulos** (píxeles de 12 mm) quedan en una cuadrícula dentro de la letra. El punto verde marca el primer LED de cada grupo (activa **Ruta de la cinta** para verla). **Instala la cinta igual que la ruta**; si no se puede, usa el escaneo de siempre.
- Desde 0.32 el mapa **no se envía al letrero** desde aquí: el instalador pone la cinta a su manera, así que el mapa real sale del **escaneo con el teléfono**. La ruta sirve de referencia y para la guía.
- **Vista de noche**: carga una **foto de la fachada**, arrastra el letrero a su lugar, cambia el tamaño con la rueda del mouse o el deslizador y elige un efecto. **Guardar imagen para el cliente (PNG)** sirve para mandarla junto con la cotización.
- **Archivos de corte (SVG / DXF)** para Aspire, LightBurn o Illustrator, a escala 1:1 en mm, con capas: **CORTE** (rojo) el dibujo, **AGUJEROS** (azul) un agujero por píxel en los grupos de módulos (diámetro editable, 12 mm por defecto), **RUTA** (verde) el camino de la cinta con sus saltos y **TEXTO** con el nombre y los LED de cada grupo.
- **Usar esta vista en la cotización**: la imagen de noche va en la **Cotización PDF** para que el cliente vea su letrero encendido. Sin imagen, la cotización lleva el dibujo del letrero con sus LED.

### 12c. Plantillas y documentos para el cliente

- **Nuevo** (icono de hoja con +) ofrece **Vacío** o una **plantilla**: *Rótulo pixel 2 x 1 m* (base ACM, volumen y tapa de PVC con impresión UV, como el Pixel Fox), *Neón LED 2ª generación*, *Letras volumétricas en acrílico* (desde 0.27), *Letras 3D iluminadas*, *Caja de luz*, *Logo de neón*, *Pantalla de píxeles 12 mm* y *Contorno de fachada*. Cada una trae grupos, LEDs, materiales y horas típicas: cambia medidas y precios y listo. Tus precios, margen e IVA se mantienen.
- La **Cotización PDF** muestra el letrero (vista de noche o dibujo) bajo los datos del cliente.
- La **Guía de armado PDF** trae la página **Ruta de la cinta**: dónde empieza cada grupo (punto), hacia dónde va (flecha), los números de LED y los saltos de cable (línea punteada).
- **Argumento de venta (desde 0.26)**: en *Energía* y en la cotización, el ahorro frente a un **neón de vidrio** del mismo largo que los grupos de contorno (se calcula con unos 18 W por metro, siempre a plena potencia) en pesos al año, y el voltaje de las luces (**baja tensión**). Cambia **Precio kWh** (ahora $250 por defecto, Chile 2026) y **Horas al día** para tu cliente.

### 12d. Planificador en el teléfono

El Planificador también funciona en el teléfono (Android), para cotizar en el local del cliente:
- Arriba se ve siempre el **Total cliente**. **Biblioteca**, **Mi empresa** y **Compartir plan** están en el menú **⋮**.
- **Cotización PDF**, **Lista de compra PDF** y **Guía de armado PDF** se abren en **Compartir**: mándalos por WhatsApp o correo al momento.
- **Compartir plan (.pfplan)** pasa el plan al PC (correo, Drive…) para seguir allá con el Estudio o los archivos de corte.

## 13. Modo cliente (PIN): control simple para el dueño del local

**Para qué sirve:** el dueño del local no es instalador. Con el modo cliente, cuando él abre la app en su teléfono ve **solo botones grandes**: prender, apagar, brillo y los shows que tú elegiste (por ejemplo *Normal*, *Navidad*, *Oferta*). No puede borrar el mapa, cambiar ajustes ni romper nada. Tú entras con tu PIN cuando vas a hacer mantenimiento.

Con el letrero conectado, pulsa **Modo cliente (PIN)**:
1. Escribe el **nombre del local**, un **PIN de instalador** (4 a 8 números, no se lo des al cliente) y el **brillo máximo** que el cliente puede poner (protege la fuente y los LED).
2. Marca los **programas** que verá el cliente: el show del Estudio, el show de la línea de tiempo y los presets con nombre de WLED. Cambia el texto y el icono de cada botón.
3. **Probar como cliente** muestra cómo se verá. **Guardar en el letrero** lo deja en el ESP32 (`/pfclient.json`).

Desde ese momento, cualquier teléfono con la app que se conecte al letrero abre el **control del cliente**: encender/apagar, brillo y botones grandes. Para salir y usar todo lo demás, toca el **candado** y escribe el PIN. **Quitar modo cliente** lo desactiva.

Consejo: en WLED (*Config → Security & Updates*) pon también un **Settings PIN**, así nadie cambia la configuración desde el navegador.

## 14. Instalación y mantenimiento (desde 0.21)

Con el letrero conectado, pulsa **Instalación y mantenimiento**. Tiene tres herramientas:

1. **Prueba de instalación.** La app enciende el letrero paso a paso y tú contestas **OK** o **Falla** (con una nota si quieres):
   - **Todo blanco al 30 %**: todos los LED encendidos y del mismo blanco hasta el final. Si al final se ven amarillos, falta inyectar corriente.
   - **Rojo, verde y azul**: si el rojo se ve verde, cambia el orden de color a GRB en WLED (*Config → LED Preferences*).
   - **Cada grupo** (los del escaneo por grupos, o toda la cinta si no hay grupos): solo ese grupo encendido, el **primer LED verde** y el **último rojo**. Así ves de inmediato si un grupo quedó al revés o si falta una letra.

   Desde 0.32 los colores se mandan directo a la placa y, al terminar o al salir, **el letrero vuelve solo** al efecto o show que tenía. Si una prueba no enciende nada, revisa que estés conectado al letrero (arriba debe decir su nombre).

   Al terminar te da el **Acta de instalación** en PDF: el resultado de cada prueba, la etiqueta del letrero y espacio para la firma del instalador y del cliente.
2. **Etiqueta del letrero (QR).** Una etiqueta de **10 × 7 cm** para pegar dentro del letrero, junto a la placa: nombre, LED, fuente, fecha y tu teléfono (de *Mi empresa* en el Planificador). Un QR **conecta al Wi-Fi** del letrero y otro **abre el control**. La clave del Wi-Fi es opcional: déjala vacía si no quieres que se vea. Imprime al 100 %.
3. **Respaldo en un archivo.** **Guardar respaldo** baja todo lo del letrero (mapa, grupos, shows, presets, modo cliente, foto y ajustes) a un archivo `.pfbackup`. Si la placa se daña o quieres clonar un letrero, pones una placa nueva con el firmware Pixel Fox, conectas y **Restaurar respaldo**. Marca **Mantener los ajustes de esta placa** si la nueva placa ya tiene su nombre, pines y Wi-Fi configurados. Las claves del Wi-Fi nunca se guardan en el respaldo.
4. **Salud del letrero.** Una lista con verde (bien), amarillo (revisar) o rojo (atención) y qué hacer en cada caso: firmware, hora de la placa, reinicios (cortes de luz), señal Wi-Fi, corriente frente al límite de la fuente, velocidad de los efectos, memoria y espacio de archivos. Se actualiza cada 5 s. El botón de arriba a la derecha **copia un informe** para enviarlo por WhatsApp o correo.

## 15. Horario inteligente (desde 0.22)

Con el letrero conectado, pulsa **Horario inteligente**. El letrero se enciende y apaga solo, sin teléfono:

- **Ciudad**: elige la más cercana (Arica a Punta Arenas). Con ella la placa calcula la **puesta de sol** de cada día.
- **Encender al atardecer** (puedes adelantar o atrasar hasta 59 min) o **a una hora fija**. La app muestra a qué hora se pone el sol hoy.
- **Qué se muestra**: el show del editor, el show del Estudio o cualquier preset con nombre.
- **Apagar a una hora** (opcional) y los **días** de la semana.

Pulsa **Guardar en el letrero**. Se guarda en la placa (en los temporizadores de WLED).

**La hora:** sin internet la placa no sabe la hora. La app se la envía **cada vez que te conectas**, también el cambio de horario de verano. Si el letrero se queda sin luz, conéctate una vez con la app. Para que nunca la pierda, pon un reloj **DS3231** en la placa.

## 16. Texto en vivo (desde 0.23)

Para letreros de **píxeles** (pantallas de módulos o píxeles de 12 mm). En letras o logos de contorno el texto no se lee.

1. Con el letrero conectado, pulsa **Texto en vivo (letreros de píxeles)**.
2. Escribe el texto o toca un atajo: **Hora**, **Fecha**, ABIERTO, OFERTA -50 %... La hora y la fecha las pone la placa sola y cambian solas.
3. Elige color, velocidad y tamaño de letra, y pulsa **Mostrar en el letrero**. Sigue corriendo sin el teléfono.
4. **Mostrar y guardar como botón** lo guarda como preset: aparece como botón en el **modo cliente**, así el dueño del local cambia el texto con un toque.

Los acentos y la ñ se muestran sin tilde (la placa solo dibuja letras simples). Máximo 64 letras.

## 17. Mis letreros (desde 0.23)

Cada letrero al que te conectas se guarda solo en **Mis letreros** (debajo de la dirección). Ahí ves todos tus letreros:

- **Verde / amarillo / rojo**: su salud (ver §14). **Nube tachada**: no responde (otra red o apagado).
- El **interruptor** lo enciende o apaga sin abrirlo.
- **Toca uno** para abrirlo; con **⋮** le cambias el nombre o lo quitas de la lista.

Solo responden los letreros de la red en la que está tu teléfono o PC (el Wi-Fi del local o el punto de acceso del letrero).

**Sincronizar letreros (desde 0.24).** En **Mis letreros**, el botón de flechas abre *Sincronizar letreros*. Marca con el **círculo** el letrero líder y con la **casilla** los que lo siguen (al elegir el líder se marcan todos los demás). Pulsa **Sincronizar**: lo que cambies en el líder (efecto, colores, brillo, opciones) se ve al instante en todos, también sin el teléfono. **Separar todos** vuelve a dejar cada letrero solo. Todos deben estar en el **mismo Wi-Fi del local** (no funciona entre puntos de acceso separados).

## 18. Pantalla al letrero (desde 0.25, PC con Windows)

Muestra **en vivo en el letrero** lo que se ve en una parte de la pantalla del PC: un video de YouTube, una presentación, un juego o un visualizador de música.

1. Conéctate al letrero (debe tener mapa escaneado).
2. Pulsa **Pantalla al letrero (video en vivo)**.
3. Deja **Toda la pantalla** o apágalo y escribe la parte: **X, Y** (esquina de arriba a la izquierda), **Ancho** y **Alto** en píxeles de pantalla.
4. Elige los **cuadros por segundo** (25 va bien) y el **brillo**, y pulsa **Mostrar en el letrero**.

La forma del letrero se pone encima de esa parte de la pantalla sin estirarla, y cada LED toma el color que tiene debajo. Abajo ves una vista de los LED con los colores enviados. Funciona solo mientras esta pantalla está abierta; al pulsar **Detener**, el letrero vuelve solo a su show en unos segundos. Mejor con el PC conectado al mismo Wi-Fi que el letrero.

¿Quieres que quede en el letrero **sin el PC**? Usa **Grabar pantalla** en el Estudio (§7b, punto 9d): graba unos segundos y queda como clip del show.

## 19. Matriz LED: pantalla rectangular

Desde 0.39 las matrices (pantallas de píxeles en filas, o un árbol de tubos iguales) se ponen en **Placa y LED** (§2c): **+ Matriz** en la salida de su pin. No hace falta escanear: el orden de los LED se sabe. Escribe **ancho** y **alto**, la **esquina donde empieza**, **filas o columnas** y **zigzag**. Puedes tener varias, junto al letrero escaneado, y moverlas en el mapa. Una matriz hecha con 0.37 aparece sola en *Placa y LED*.

## 11. Problemas frecuentes

| Problema | Solución |
|---|---|
| Parte del letrero queda congelada en efectos WLED | Envía el mapa otra vez desde la app |
| El escaneo encuentra pocos LEDs | Deja encendido el **escaneo a color**, teléfono fijo, y baja la barrita ☀ hasta que el taller se vea negro. Luego **Escanear sólo los que faltan**. Si sigue fallando, **Enviar informe del escaneo** y mándanoslo |
| La app dice 1000 LED (o otro número raro) | Actualiza a 0.32 o más nueva: lee el número real |
| Un clip con 🎤 se mueve raro | Falta el firmware 0.33 en el letrero |
| Los efectos PF no siguen la forma | Falta el mapa: escanear y enviar |
| El texto y el logo están cambiados | Revisa `textFrom` |
| El color que elijo no cambia el efecto PF | Elige una paleta "\* Color 1" / "\* Colors 1&2" (punto 6) |
| La música no hace nada | Punto 8: AGC Normal, Gain 60, agujero del micrófono libre |
