# Pixel Fox para empezar (guía rápida)

Esta guía es corta a propósito. Te dice **qué hace cada parte** y **qué apretar**, en orden. El manual completo explica todo lo demás.

## Las 3 partes

| Parte | Qué es | Para qué la usas |
|---|---|---|
| **El letrero** | La placa ESP32 con el programa Pixel Fox, conectada a tus LED | Guarda el show y lo repite solo, también después de un corte de luz. No necesita el teléfono ni el PC encendidos. |
| **El teléfono** | La app Pixel Fox (Android) | Escanear dónde está cada LED, elegir efectos, armar un show simple. |
| **El PC** | El programa Pixel Fox (Windows) | El **Estudio** para shows con línea de tiempo, imágenes y videos, y el **Planificador** para cotizar. |

**La regla de oro:** lo que ves en el teléfono o el PC es una vista previa. El letrero cambia de verdad recién cuando tocas **Enviar al letrero**.

## La primera vez (un letrero nuevo)

Sigue la pantalla de inicio de arriba hacia abajo. Los pasos listos llevan ✓.

1. **Poner el programa en la placa.** En el PC: paso 2, **Instalar en una placa nueva (USB)**. Conecta la ESP32 con un cable USB de datos, toca **Detectar placa** y después **Borrar e instalar**.
2. **Wi‑Fi y LED.** En la misma pantalla escribe el nombre y la clave de tu Wi‑Fi (2,4 GHz), el tipo de LED, cuántos LED tienes y el pin. Toca **Guardar en la placa**. Cuando diga **¡Listo!**, toca **Conectar a este letrero**.
3. **Placa y LED** (paso 2, con el letrero conectado). Para cada pin: el tipo de LED y sus partes en orden, **cintas** y **matrices** (ancho × alto y dónde empieza la cinta; no hay que escanearlas). En una matriz toca **Probar el orden en el letrero**: fila 1 roja, columna 1 verde, LED 1 blanco; si no calza, cambia esquina o **Por columnas**. Revisa el **limitador de brillo** (apagado = brillo completo) y el **micrófono** (INMP441 o MAX4466; habla: el nivel debe subir). **Guardar en la placa** y espera **✓ La placa confirmó lo guardado**.
4. **El mapa de las cintas con forma** (logo, letras): en el teléfono, paso 3, **Escanear**. Pon el teléfono quieto en un soporte, mirando el letrero, y sigue lo que dice la pantalla.
5. **Probar.** En el teléfono, **Efectos**: toca un cuadrito y míralo en el letrero.
6. **Guardar un show.** En el teléfono, **Mi show** (lista de efectos con segundos) o en el PC, el **Estudio**. Toca **Enviar al letrero**.
7. **Entregar.** Instalación y mantenimiento: **Guardar respaldo**, **Prueba de instalación** y, si quieres, el **modo cliente** (control simple con PIN para el dueño del local).

## El día a día

- **Cambiar lo que muestra:** Estudio o Mi show, y **Enviar al letrero**.
- **Ajustar un efecto con música:** en el Estudio, haz clic en el bloque y toca **Probar en el letrero**. El letrero lo toca con su micrófono y cada cambio se ve al instante. Al terminar toca **Dejar de probar** y después **Enviar al letrero**.
- **Poner una foto o un logo:** Estudio, **Mis imágenes**, **Importar imagen**, **Quieta**. Si sale de lado, **Girar 90°**. Lo puedes cambiar después en el panel derecho del bloque.
- **Poner un video:** Estudio, **Mis imágenes**, **Abrir video** (archivo del PC) o **Grabar pantalla** (YouTube, con el marco naranjo).

## Si algo falla

| Pasa esto | Haz esto |
|---|---|
| El letrero no aparece en la app | El teléfono o el PC tiene que estar en la **misma Wi‑Fi** que el letrero. Toca **Buscar placas en la red** (paso 2). Si no aparece, desenchufa la placa 10 segundos y busca otra vez. **No uses «Instalar en una placa nueva» para reconectar**: borra toda la placa. |
| El letrero se quedó pegado | Desenchúfalo 10 segundos. Si vuelve a pasar, anota **qué hiciste justo antes** y mándamelo. |
| Los efectos con música casi no se ven | Usa **Probar en el letrero**: mira el nivel del micrófono y sube **Sensibilidad**. En la vista del PC el sonido es de ejemplo (el PC no escucha). |
| Una placa nueva se ve muy tenue | **Placa y LED** > apaga el **Limitador de brillo** y **Guardar en la placa**. |
| Algo se ve corrido o al revés | Vuelve a escanear (paso 3). En una matriz: **Placa y LED** > **Probar el orden en el letrero** y cambia esquina, filas/columnas o zigzag hasta que calce. |
| Guardé y dice en rojo «La placa NO quedó…» | Toma una foto de la pantalla y mándamela. Toca **Guardar en la placa** otra vez. |
| Antes de actualizar el programa | **Guardar respaldo**. Si algo sale mal, **Restaurar respaldo**. |
