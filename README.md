# MEDIKIT 8.0.4 — Fresh & Friendly

Aplicación Flutter para Android que permite organizar medicamentos por perfil, programar recordatorios y escanear etiquetas. Incluye los modelos TFLite y los catálogos de medicamentos de Ecuador.

## Compilar para Android

La compilación se verificó con Flutter 3.50.1, JDK 21, Android SDK 36 y NDK 28.2.13676358. El proyecto incluye Gradle Wrapper 9.3.1. La app requiere Android 8.0 o superior.

Desde la carpeta que contiene `pubspec.yaml`, ejecuta:

```sh
flutter doctor -v
flutter pub get
flutter analyze --no-fatal-infos lib test
flutter test
flutter build apk --release
```

El APK queda en `build/app/outputs/flutter-apk/app-release.apk`. La compilación habitual conserva el identificador `com.example.medikit`.

### APK de instalación independiente

Este APK aparece como **MEDIKIT Prueba** y usa el identificador `com.example.medikit.standalone`. Puede convivir con la instalación habitual porque Android guarda los datos de cada app por separado. Para transferir tus medicamentos, horarios y perfiles, copia el respaldo JSON desde la app anterior y restáuralo en la nueva.

En Linux o macOS, ejecuta:

```sh
ORG_GRADLE_PROJECT_medikitStandalone=true flutter build apk --release
```

En Windows, ejecuta:

```powershell
powershell -ExecutionPolicy Bypass -File .\CREAR_APK.ps1 -InstalacionIndependiente
```

El APK de prueba se firma con la clave de depuración local. Para actualizar una instalación del mismo identificador, Android requiere que el APK nuevo esté firmado con la misma clave. Configura una clave de publicación propia si vas a distribuir la aplicación.

## Cambios del escáner

- Los recursos del OCR integrado se empaquetan sin compresión para que el lector nativo pueda abrirlos por descriptor.
- El escáner reintenta la lectura con un JPEG normalizado y orientaciones alternativas. Distingue un fallo del lector de una foto donde no detectó texto.
- El escáner y el detector visual usan exclusivamente ML Kit Latino 16.0.1 integrado en el APK. Android decodifica la foto y entrega el bitmap al lector nativo.
- La optimización de código Android queda desactivada en esta compilación. En la prueba del APK con R8, los registradores de ML Kit perdían los constructores que el SDK llama por reflexión.
- Los filtros del botiquín tienen texto oscuro sobre fondos claros. El botón de análisis y el avatar personal predeterminado usan la paleta activa.


## Subir a GitHub

Crea un repositorio vacío en GitHub. Desde esta carpeta inicializa Git y sustituye la URL de ejemplo por la de tu repositorio:

```sh
git init -b main
git add .
git commit -m "Agregar proyecto MEDIKIT v8"
git remote add origin https://github.com/USUARIO/REPOSITORIO.git
git push -u origin main
```

## Cambios

- Tema Fresh & Friendly, con cuatro paletas persistentes en Perfil.
- Cuenta local opcional, invitado, contrasena derivada con PBKDF2-HMAC-SHA256 y codigo de recuperacion. No hay Google, correo de recuperacion, servidor ni cifrado de la base de datos. Guarda el codigo fuera de la app.
- Hasta ocho perfiles personales/familiares con colores distintos, botiquin y horarios independientes. No se puede borrar un perfil que tenga medicamentos hasta retirar sus registros.
- Inicio con agenda y progreso del dia, filtros de caducidad y stock, registro de tomas e historial de siete dias. No modifica automaticamente las existencias ni las dosis.
- Recordatorios para todos los perfiles con accion Android `Ya lo tome`/`Taken`, independiente de la pantalla activa. La aplicacion necesita permiso de notificaciones; Android puede retrasar las alarmas inexactas. El planificador original conserva un horizonte de 120 dias para horarios con fecha de fin y un maximo de 250 avisos pendientes; abrir la app renueva el plan.
- Sugerencias del catalogo manual por prefijo desde tres caracteres; completa nombre, concentracion y presentacion cuando existen. No inventa lote, caducidad ni cantidad.
- Pantalla de escaneo simplificada; oculta el texto OCR y los detalles tecnicos en ajustes. Carga diferida del motor y del indice manual, busqueda con debounce, miniaturas con limite de decodificacion y serializacion de escrituras.
- El catálogo de reconocimiento se descomprime e indexa en un isolate en segundo plano al iniciar el escaneo.
- Migracion de datos antiguos al perfil personal. El respaldo JSON incluye medicamentos, horarios y perfiles; no incluye contrasena ni historial de tomas.

## Verificacion antes de usar

Ejecuta el análisis y las pruebas automáticas antes de compilar. Comprueba en un teléfono:

1. Crear cuenta, bloquear, entrar con contrasena, recuperar con codigo, modo invitado en instalacion nueva.
2. Cambiar de paleta y reiniciar la app. Crear dos perfiles, agregar medicamentos y horarios en ambos; cambiar de perfil.
3. Escribir tres letras para buscar en el catalogo. Confirmar que los campos no conocidos siguen editables y que el escaneo multifoto conserva sus resultados.
4. Con notificaciones habilitadas, crear un horario a pocos minutos, cerrar la app sin forzar su detencion, tocar Ya lo tome y confirmar el historial. Repetir con otro perfil, con la app en primer plano y despues de reiniciar Android. Revisar los avisos de stock y caducidad.
5. Editar/eliminar un horario y comprobar que los avisos antiguos no registran una toma incorrecta. Pulsar dos veces una accion y confirmar que no se duplica el historial.
6. Exportar e importar un respaldo, comprobar los perfiles y los horarios. Probar una copia de la version 7.

