# Manual de usuario de JechRec

## Contenido

1. [Instalar](#1-instalar)
2. [Permisos](#2-permisos)
3. [La ventana principal](#3-la-ventana-principal)
4. [Elegir qué grabar](#4-elegir-qué-grabar)
5. [Cámara](#5-cámara)
6. [Audio](#6-audio)
7. [Video y archivos](#7-video-y-archivos)
8. [Grabar](#8-grabar)
9. [Atajos](#9-atajos)
10. [Biblioteca](#10-biblioteca)
11. [Solución de problemas](#11-solución-de-problemas)
12. [Actualizar y desinstalar](#12-actualizar-y-desinstalar)

## 1. Instalar

1. Instala **Xcode** desde la App Store, ábrelo una vez y acepta la licencia.
2. Abre **Terminal** y selecciona Xcode:

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

3. Entra en la carpeta del proyecto y compila:

```bash
cd ruta/a/JechRec
bash build.sh
```

La app queda instalada en **Aplicaciones**.

### Firma recomendada

Con un certificado gratuito, macOS conserva los permisos entre compilaciones.

1. En Xcode, abre **Settings > Accounts** y agrega tu Apple ID.
2. Selecciona tu cuenta, abre **Manage Certificates**, pulsa **+** y elige **Apple Development**.

El script lo detecta solo. Si pide acceso al llavero, elige **Permitir siempre**.

## 2. Permisos

En **Ajustes del Sistema > Privacidad y seguridad** activa JechRec en:

| Permiso | Para qué |
|---|---|
| Grabación de pantalla y audio del sistema | Capturar la pantalla |
| Cámara | Mostrar tu cámara |
| Micrófono | Grabar tu voz |

Después de activarlos, cierra la app con `⌘Q` y ábrela de nuevo.

## 3. La ventana principal

La barra lateral tiene cuatro secciones:

- **Grabar:** vista previa, fuente, opciones de video y carpeta.
- **Cámara:** dispositivo y apariencia.
- **Atajos:** combinaciones de teclas.
- **Biblioteca:** tus grabaciones.

El diseño se adapta al ancho: en ventanas anchas las opciones van a la derecha y en ventanas angostas van debajo.

## 4. Elegir qué grabar

La fuente se elige antes de grabar.

### Pantalla completa

Graba todo un monitor. Si tienes varios, elígelo en la lista. Con el atajo se usa el monitor donde está el puntero.

### Ventana

Abre el selector con miniaturas, agrupadas así:

- **En este Espacio**
- **A pantalla completa en otro Espacio**
- **En otros Espacios u ocultas**

Puedes buscar por nombre de app o título, y pulsar **Actualizar** si abriste algo nuevo. Al elegir una ventana de otro Espacio, JechRec activa su app para que macOS cambie a ese Espacio.

Si no cambia solo:

1. Ve a **Ajustes del Sistema > Escritorio y Dock > Mission Control**.
2. Activa la opción que cambia a un Espacio con ventanas abiertas al cambiar de aplicación.
3. Si la app tiene varias ventanas en distintos Espacios, desliza manualmente hasta la correcta antes de grabar.

La agrupación es aproximada: macOS no indica a las apps en qué Espacio está cada ventana.

### Área

Arrastra sobre la pantalla. Antes puedes fijar la proporción: libre, 16:9, 9:16 o 1:1. Con `Esc` cancelas.

## 5. Cámara

Actívala desde **Cámara**, desde los controles inferiores o con `⌃⌥C`.

| Quiero | Cómo |
|---|---|
| Moverla | Arrástrala |
| Cambiar el tamaño | Tira de una esquina, usa la rueda o pellizca |
| Verme en grande | Doble clic (otro doble clic para volver) |
| Volver al inicio | **Restablecer posición y tamaño** |

Opciones: forma (círculo, redondeado 4:3, cuadrado, 16:9 o 9:16), sombra, efecto espejo y **Efectos de video** de macOS.

El botón para cambiar el tamaño aparece al pasar el puntero. Si el puntero está sobre la cámara al grabar, ese botón sale en el video.

## 6. Audio

Activa o desactiva **Micrófono** y **Sistema** en los controles inferiores. La entrada del micrófono se elige en la tarjeta **Micrófono**. El audio no se puede cambiar mientras grabas.

## 7. Video y archivos

| Opción | Recomendación |
|---|---|
| Resolución | Original para máxima nitidez, 1080p para archivos más livianos |
| FPS | 60 para demostraciones, 30 para clases largas |
| Códec | HEVC pesa menos, H.264 es más compatible |
| Formato | MP4 para publicar, MOV para editar |
| Cuenta regresiva | 3 s |

También puedes mostrar el cursor, resaltar los clics y **Ocultar JechRec al grabar**.

En **Guardar en** cambias la carpeta (por defecto `Películas/JechRec`) y el nombre base. A cada archivo se le añade fecha y hora.

## 8. Grabar

1. Elige la fuente y revisa la vista previa.
2. Pulsa **Grabar** o `⌥⌘R`.
3. Tras la cuenta regresiva aparece la barra flotante con el tiempo, cámara, pausa y detener. La barra no sale en el video.
4. Para terminar, pulsa detener o `⌥⌘R`.

Un marco rojo indica la zona grabada y tampoco sale en el video.

## 9. Atajos

En **Atajos** haz clic en una combinación y presiona la nueva. Debe incluir `⌘`, `⌥` o `⌃`. La `X` quita el atajo.

La línea **Probar** muestra el último atajo detectado. Un triángulo amarillo indica que la combinación no se pudo registrar.

## 10. Biblioteca

Doble clic reproduce. Con clic derecho puedes mostrar en Finder, compartir o mover a la Papelera. Se listan los MP4 y MOV de la carpeta de salida.

## 11. Solución de problemas

| Problema | Solución |
|---|---|
| Sigue pidiendo permiso de pantalla | Ejecuta `tccutil reset ScreenCapture com.jech.jechrec` y permite de nuevo |
| La vista previa está vacía | Revisa el permiso y que la ventana elegida esté visible |
| No aparece una ventana | Quítale el minimizado y pulsa **Actualizar** |
| Un atajo no responde | Prueba otra combinación o restaura los originales |
| La compilación falla | Ejecuta `bash build.sh 2>&1 \| tee build.log` y revisa las líneas con `error:` |
| Una parte no se unió | El aviso indica la carpeta oculta donde quedaron las partes |

Antes de una grabación importante, haz una prueba corta y revisa imagen y audio.

## 12. Actualizar y desinstalar

Para actualizar:

```bash
git pull
bash build.sh
```

Para desinstalar, arrastra JechRec desde Aplicaciones a la Papelera. Tus videos se conservan.
