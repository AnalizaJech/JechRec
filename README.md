<p align="center">
  <img src="docs/assets/banner.svg" alt="JechRec, grabador de pantalla para macOS" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 26 o posterior">
  <img src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift y SwiftUI">
  <img src="https://img.shields.io/badge/ScreenCaptureKit-nativo-0A84FF?style=flat-square" alt="ScreenCaptureKit">
  <img src="https://img.shields.io/badge/versi%C3%B3n-4.1-30D158?style=flat-square" alt="Versión 4.1">
</p>

<p align="center">
  <a href="https://github.com/AnalizaJech/JechRec/releases/latest/download/JechRec.dmg">
    <img src="https://img.shields.io/badge/Descargar_para_macOS-JechRec.dmg-FF453A?style=for-the-badge&logo=apple&logoColor=white" alt="Descargar JechRec para macOS">
  </a>
</p>

<p align="center">
  <a href="#instalación">Instalación</a> ·
  <a href="#funciones">Funciones</a> ·
  <a href="#atajos">Atajos</a> ·
  <a href="docs/MANUAL.md">Manual</a> ·
  <a href="#para-desarrolladores">Desarrolladores</a>
</p>

---

## Instalación

No necesitas Xcode.

| Paso | Qué hacer |
|:---:|---|
| **1** | Descarga `JechRec.dmg` con el botón de arriba. |
| **2** | Ábrelo y arrastra **JechRec** a **Aplicaciones**. |
| **3** | Abre la app. macOS la bloqueará la primera vez. |
| **4** | En **Ajustes del Sistema > Privacidad y seguridad**, pulsa **Abrir de todos modos**. |
| **5** | Permite pantalla, cámara y micrófono, y vuelve a abrir la app. |

> [!IMPORTANT]
> El bloqueo aparece porque la app no está notarizada por Apple. Continúa solo si confías en este repositorio.

## Funciones

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>Captura</h3>
      Pantalla completa, una ventana (también de otros Espacios) o un área libre, 16:9, 9:16 o 1:1.
    </td>
    <td width="50%" valign="top">
      <h3>Cámara flotante</h3>
      Arrástrala y cambia su tamaño sobre la pantalla. Cinco formas, sombra y doble clic para verte en grande.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <h3>Audio</h3>
      Sonido del sistema y micrófono, cada uno con su interruptor.
    </td>
    <td valign="top">
      <h3>Control</h3>
      Barra flotante que no sale en el video, pausa, atajos globales y menú superior.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <h3>Calidad</h3>
      HEVC o H.264, 30 o 60 fps, resolución original, 1080p, 1440p o 4K, en MP4 o MOV.
    </td>
    <td valign="top">
      <h3>Organización</h3>
      Carpeta y nombre a tu gusto, vista previa y biblioteca de grabaciones.
    </td>
  </tr>
</table>

## Tu primera grabación

```mermaid
flowchart LR
    A[Elige la fuente] --> B[Activa cámara y audio]
    B --> C[Revisa la vista previa]
    C --> D[Graba]
    D --> E[Detén y revisa en Biblioteca]
```

## Atajos

| Acción | Atajo |
|---|:---:|
| Grabar o detener | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>R</kbd> |
| Pausar o reanudar | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>P</kbd> |
| Pantalla completa | <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>1</kbd> |
| Elegir ventana | <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>2</kbd> |
| Elegir área | <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>3</kbd> |
| Cámara | <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>C</kbd> |

Todos se pueden cambiar o quitar en la sección **Atajos**.

## Preguntas frecuentes

<details>
<summary><b>La app no detecta un permiso que ya di</b></summary>
<br>

Cierra JechRec, ejecuta esto en Terminal y vuelve a dar el permiso:

```bash
tccutil reset ScreenCapture com.jech.jechrec
```
</details>

<details>
<summary><b>¿Puedo grabar una sola pestaña del navegador?</b></summary>
<br>
macOS captura ventanas, no pestañas. Saca la pestaña a su propia ventana.
</details>

<details>
<summary><b>No aparece una ventana en el selector</b></summary>
<br>
Las ventanas minimizadas no se pueden grabar. Restáurala y pulsa <b>Actualizar</b>.
</details>

<details>
<summary><b>Limitaciones conocidas</b></summary>
<br>

- Si grabas una ventana y cambias de Espacio, esa ventana deja de verse en la grabación.
- El audio del sistema y el micrófono pueden quedar en pistas separadas.
- No incluye integración con Siri.
</details>

## Para desarrolladores

Requiere Xcode 27.

```bash
git clone https://github.com/AnalizaJech/JechRec.git
cd JechRec
bash build.sh      # compila e instala
bash release.sh    # genera dist/JechRec.dmg
```

<details>
<summary><b>Estructura del proyecto</b></summary>

```
Sources/JechRec/
  App.swift             Arranque y barra de menús
  RecorderModel.swift   Estado, fuentes y grabación
  Capture.swift         ScreenCaptureKit y unión de partes
  Camera.swift          Cámara flotante
  Views.swift           Interfaz
  Overlays.swift        Cuenta regresiva, barra y selector de área
  Shortcuts.swift       Atajos globales
  Library.swift         Carpeta de salida y biblioteca
```
</details>

---

<p align="center">
  Creado por <a href="https://github.com/AnalizaJech">Analiza Jech</a>
</p>
