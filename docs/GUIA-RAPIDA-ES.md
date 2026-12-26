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
3. **El mapa (dónde está cada LED).**
   - Letrero con forma (logo, letras): en el teléfono, paso 5, **Escanear**. Pon el teléfono quieto en un soporte, mirando el letrero, y sigue lo que dice la pantalla.
   - Pantalla o árbol rectangular: paso 5, **Matriz LED**. Escribe ancho × alto y dónde empieza la cinta. No hay que escanear.
4. **Probar.** En el teléfono, **Efectos**: toca un cuadrito y míralo en el letrero.
5. **Guardar un show.** En el teléfono, **Mi show** (lista de efectos con segundos) o en el PC, el **Estudio**. Toca **Enviar al letrero**.
6. **Entregar.** Instalación y mantenimiento: **Guardar respaldo**, **Prueba de instalación** y, si quieres, el **modo cliente** (control simple con PIN para el dueño del local).

## El día a día

- **Cambiar lo que muestra:** Estudio o Mi show, y **Enviar al letrero**.
- **Ajustar un efecto con música:** en el Estudio, haz clic en el bloque y toca **Probar en el letrero**. El letrero lo toca con su micrófono y cada cambio se ve al instante. Al terminar toca **Dejar de probar** y después **Enviar al letrero**.
- **Poner una foto o un logo:** Estudio, **Mis imágenes**, **Importar imagen**, **Quieta**. Si sale de lado, **Girar 90°**.
- **Poner un video:** Estudio, **Mis imágenes**, **Abrir video** (archivo del PC) o **Grabar pantalla** (YouTube, con el marco naranjo).

## Si algo falla

| Pasa esto | Haz esto |
|---|---|
| El letrero no aparece en la app | El teléfono o el PC tiene que estar en la **misma Wi‑Fi** que el letrero. Desenchufa la placa 10 segundos y vuelve a enchufarla. |
| El letrero se quedó pegado | Desenchúfalo 10 segundos. Si vuelve a pasar, anota **qué hiciste justo antes** y mándamelo. |
| Los efectos con música casi no se ven | Usa **Probar en el letrero** y sube **Sensibilidad**. |
| Algo se ve corrido o al revés | Vuelve a hacer el mapa (paso 5). En una matriz, revisa la esquina donde empieza y el zigzag. |
| Antes de actualizar el programa | **Guardar respaldo**. Si algo sale mal, **Restaurar respaldo**. |
