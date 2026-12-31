<p align="center">
  <img src="docs/images/banner.jpg" alt="RE2R PS5 VR: tu cabeza, tus manos, Raccoon City">
</p>

<p align="center">
  <b>Resident Evil 2 (2019) desde adentro, en el PlayStation VR2, nativo en PS5.</b><br>
  En primera o tercera persona, a 90 cuadros por segundo, con tu cabeza y tus manos. Sin PC en el medio.
</p>

<p align="center"><a href="README.md">English</a> · <a href="#cómo-se-usa">Cómo se usa</a> · <a href="#controles">Controles</a> · <a href="#recargar">Recargar</a> · <a href="#si-algo-falla">Si algo falla</a></p>

---

La comisaría siempre estuvo pensada para recorrerla con una linterna en la mano. Esto te pone ahí: el juego dibuja una vista para cada ojo, la cámara es tu cabeza, y con los controles Sense del PS VR2 los brazos del personaje son los tuyos. Apuntás apuntando, sostenés la escopeta con las dos manos, y cuando se vacía el cargador lo sacás, ponés otro y tirás de la corredera.

<p align="center">
  <img src="docs/images/weapons.webp" width="800" alt="Lo que ve un ojo en el hall de la comisaría: una pistola que sale de la cadera y se recarga rápido, un subfusil con las dos manos y su recarga, una escopeta y el lanzallamas">
  <br><sub>Lo que ve el ojo derecho. Capturado en una PS5 Pro. Brillo aumentado para que se vea mejor.</sub>
</p>

> [!IMPORTANT]
> **Es una alpha, y sale para juntar reportes.** Se hizo y se probó en una sola consola, casi siempre en el hall de la comisaría; nadie pasó la campaña con esto todavía. Usá una partida que no te importe perder, y [contá lo que no anda](#si-algo-falla).

## Requisitos

- Una PS5 que ya pueda ejecutar payloads ELF. Probado en una PS5 Pro con firmware 14.23.
- El PlayStation VR2. Los controles Sense son opcionales: sin ellos se apunta con el DualSense.
- Resident Evil 2 de PS5, `PPSA04288`, en una de dos versiones: la de **80165 tipos**, donde se probó todo, o la **01.000.003** (80240 tipos), que es nueva acá y **todavía nadie probó en una consola**. En esa, el mod busca solo la mayor parte de lo que necesita y lo revisa antes de cambiar nada; si algo no es como esperaba, avisa y el juego sigue como siempre. Si la tenés, [contá cómo te fue](../../issues/new/choose). Con cualquier otra avisa y no toca nada.
- Cualquier TV. HDR, 120 Hz y VRR pueden quedar prendidos en la consola. Mientras está el mod, el juego no usa los dos primeros.

## Cómo se usa

1. Bajá `re2vr.elf` de [Releases](../../releases) o [compilalo](docs/building.md).
2. **Con el juego cerrado**, mandá `re2vr.elf` a tu cargador de ELF, normalmente en el puerto 9021.
3. **Cuando lo pida el aviso**, prendé el visor y abrí el juego. Tenés tres minutos.
4. El visor arranca solo, unos segundos después de las primeras imágenes. **Ponételo** y cargá una partida.
5. **Prendé los dos Sense** con su botón PS y dejá el DualSense a un lado.

Los pasos 2 a 5 se repiten cada vez que abrís el juego. Mientras tanto la TV muestra los dos ojos.

Para probar todo sin jugar horas, abrí el menú con **L3 + R3** y elegí **Llenar el baúl**: armas, balas, cuchillos, granadas y curas en cualquier baúl.

## Controles

Siguen los de [REFramework](https://github.com/praydog/REFramework), el mod de VR de PC. También están en el menú, que se abre con **L3 + R3** mientras jugás. Arriba dice qué versión y qué build es, igual que cada aviso. Con **Mensajes de debug** en *No*, los avisos solo dicen lo que falla o lo que pedís.

| Sense | En primera persona |
|---|---|
| **Gatillo derecho** | Disparar. El arma siempre está lista: no hace falta apuntar antes |
| **Grip derecho** | Apuntar. Levantar el arma hasta los ojos también apunta. En la cadera derecha o sobre el hombro derecho, [guardar el arma](#guardar-el-arma) o sacarla |
| **Mano izquierda en el arma** | Apoyala ahí y la sostiene. Con el grip izquierdo la agarra enseguida y no la suelta |
| **La mira del LE 5** | Levantá el arma hasta el ojo y mirá por la mira: una marca roja chica muestra a dónde va el tiro |
| **Grip izquierdo** | En el arma o en el cinturón, para [recargar](#recargar). Con la mano arriba, el cuchillo, que corta al mover la derecha, o una granada, que se tira con el gatillo derecho |
| **Gatillo izquierdo**, un toque | Linterna. En la oscuridad también se prende sola. Mientras tu mano izquierda está en el arma, la luz sale a lo largo del caño |
| **Gatillo izquierdo** apretado + **stick izquierdo** | La cruceta: cambiar de arma |
| **Stick izquierdo** / apretado | Caminar hacia donde mirás / correr |
| **Stick derecho** / apretado | Girar / otro tipo de munición |
| **Círculo** | Recargar, como en el juego. Con un cargador nuevo en la mano izquierda, o si elegiste recargar [solo a mano](#recargar), suelta el que está en el arma |
| **Cruz** / **Triángulo** | Acción / inventario |
| **Options** / mantenido | Pausa / mapa |
| **L3 + R3**, un toque | El menú del mod. En los menús del juego, centra la vista |
| **L3 + R3**, un segundo y medio | Salir a una pantalla grande, y volver |

En tercera persona, o con el DualSense, cada botón hace lo del juego.

## Recargar

Con la mano izquierda y su grip. Con **Recarga**, en el menú, elegís cómo:

| Opción | Qué hace |
|---|---|
| *A mano o con Círculo* | La que viene puesta. Por partes, como abajo; Círculo hace todo solo, como en el juego |
| *Solo a mano* | También por partes, y Círculo es el botón del cargador: cae. Lo que se abre, se abre y se cierra con él |
| *Del cinturón* | Solo llevás la munición hasta el arma; el personaje hace el resto |
| *Solo con Círculo* | Como en el juego |

| Arma | Cómo |
|---|---|
| **Pistolas y subfusiles** | 1. Grip en la culata, o en el cargador: sale y cae<br>2. Grip en el cinturón: aparece otro en tu mano. Llevalo hasta el arma<br>3. Si el arma estaba vacía, agarrá la corredera con el grip, tirá para atrás y soltala |
| **Escopetas** | Grip en el cinturón y acercá el cartucho, uno por viaje. Después de cada tiro, bombeá: con la mano izquierda en la bomba, para atrás y para adelante |
| **Revólveres y lanzagranadas** | 1. Grip en el medio del arma: se abre<br>2. Grip en el cinturón, y llevá las balas<br>3. Grip otra vez, o una sacudida de la muñeca: se cierra |
| **Lanzallamas y Spark Shot** | Como un cargador, sin corredera: sale el tanque y entra otro |
| **Las demás** | Grip en el cinturón, y llevá la munición hasta el arma |

**Si estás apurado**, agarrá primero el cargador nuevo: grip en el cinturón y, mientras llevás la mano al arma, **Círculo**. El viejo cae y entra el nuevo. Un revólver o un lanzagranadas se abre con él, y entran las balas.

Como en un arma de verdad, la corredera solo hace falta si no quedaba nada en la recámara. Un cargador que sacás no pierde sus balas. Sin munición no hay nada en el cinturón, salvo para devolver el cargador que acabás de sacar. Mientras el arma espera que la cargues, la mano izquierda no la agarra sola.

## Guardar el arma

Con la mano derecha y su grip, sin mirar: el control vibra cuando estás en el lugar.

| Lugar | Qué va ahí |
|---|---|
| **La cadera derecha**, del otro lado de la munición | Pistolas, revólveres y magnum |
| **Sobre el hombro derecho** | Escopetas, subfusiles y lanzadores |

Con el arma en la mano, el grip la deja ahí. Sin nada, o con una del otro tipo, saca la última que tuviste. El cambio lo hace el juego, como con la cruceta. Con **Guardar el arma**, en el menú, se apaga.

## Más nítida donde mirás

El juego dibuja la imagen al 90% y después la agranda y la afila, toda por igual. Con esta opción, la parte que mirás queda más nítida que el resto, y sigue tus ojos. Es la misma imagen que dibujó el juego: no tiene más detalle, se ve mejor. Es nueva y **todavía nadie la probó en una consola**.

1. En la consola: **Ajustes**, **Accesorios**, **PlayStation VR2**, **Seguimiento ocular**. Activalo, y ajustalo una vez con el visor puesto.
2. En el juego, **L3 + R3**, **Vista**, **Más nítida donde mirás**.
3. *Con lupa, para probar* agranda lo que mirás. Si la lupa cae en otro lado, ajustá otra vez el seguimiento ocular. Después elegí *Sí* o *Sí, más*.

El mod mira tus ojos solo con la opción prendida. A dónde mirás se usa para la imagen siguiente y no se guarda: el informe dice cuántas veces se vieron los dos ojos, y el último lugar.

## Si algo falla

Apenas pase, abrí el menú, **¿Algo anda mal?**, **Marcar este momento**. Después cerrá el juego, copiá `/data/re2vr/re2vr.txt` de la consola y [abrí un reporte](../../issues/new/choose) con ese archivo. Si ya habías abierto el juego de nuevo, es `re2vr_prev.txt`. No tiene nombres, cuentas ni direcciones de red: [qué tiene](docs/reporting.md) (en inglés).

| Aviso o problema | Qué hacer |
|---|---|
| *RE2 ya está abierto* | Cerralo. El payload va primero, desde el menú de la consola |
| *No es la versión de RE2 analizada* | No es ninguna de las [dos que andan](#requisitos). No se tocó nada |
| *Este RE2 es más nuevo que el analizado, y una parte no es como esperaba* | No se tocó nada. Contalo con el archivo: dice qué parte es, y con eso se puede agregar |
| *La consola no le dio el visor al juego* | Cerrá el juego y repetí una vez. Si vuelve a pasar, apagá HDR y 120 Hz en Ajustes, Pantalla y video, y contalo |
| *No encontré el visor prendido* | Prendelo antes de abrir el juego |
| *RE2 no dejó memoria para el visor* | Cerralo y repetí una vez |
| *No pude apagar el trazado de rayos* | Apagalo en el juego: Opciones, Gráficos |
| Las manos no son las tuyas | Prendé los dos Sense. Solo funcionan en primera persona |
| El arma apunta más arriba o más abajo que tu mano | Menú, Manos y armas, Ángulo del arma |
| *El visor no ve tus ojos* | Mientras tanto queda más nítido el medio. Mirá [cómo prender el seguimiento ocular](#más-nítida-donde-mirás) |
| *No pude hacer la imagen más nítida donde mirás* | Lo demás sigue igual. Contalo, con el archivo: dice por qué |
| No se ve bien por la mira del LE 5 | Contalo, con el archivo: dice cómo está hecho el modelo |
| Un arma sale torcida en la mano, o la linterna no alumbra | Contá con qué arma, con el archivo: dice cómo va cada una en la mano |
| Se ve el cuello o la ropa por dentro | Menú, Vista, Ojos hacia adelante |
| Lo que se mueve deja un rastro | Menú, Vista, Suavizado: *Poco* |
| La imagen nada al girar la cabeza | Mantené L3 + R3 con **R1**: otra de tres formas |

Qué está probado y qué no está en el [README en inglés](README.md#status).

## Licencia

[GPL-3.0-or-later](LICENSE). Los componentes de terceros están en [THIRD_PARTY.md](THIRD_PARTY.md). Proyecto de fans no oficial, sin relación con Capcom ni con Sony Interactive Entertainment. No se incluyen archivos del juego: hace falta tu propia copia. Se usa bajo tu propia responsabilidad.
