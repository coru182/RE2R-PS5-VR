// SPDX-License-Identifier: GPL-3.0-or-later
/* Notifications, in the two languages. Plain ASCII: the console's font handles it everywhere. */
static bool spanish; /* what the player reads: see language() in loader.c */
#define SAYS(english, castellano) (spanish ? (castellano) : (english))

#define T_CLOSE_FIRST SAYS("RE2 is already open. Close it and send this again from the home screen.", \
    "RE2 ya esta abierto. Cerralo y manda esto de nuevo desde el menu de la consola.")
#define T_OPEN_NOW SAYS("Ready. Turn the headset on and open RE2.", \
    "Listo. Prende el visor y abri RE2.")
#define T_TIMEOUT SAYS("RE2 was not opened in time. Nothing was changed.", \
    "RE2 no se abrio a tiempo. No se modifico nada.")
#define T_MARKED SAYS("RE2 found. The headset starts by itself in a few seconds.", \
    "RE2 detectado. El visor arranca solo en unos segundos.")
#define T_TURN_ON SAYS("Turn the headset on: waiting for it. If it is on, close RE2 and start again.", \
    "Prende el visor: lo estoy esperando. Si ya esta prendido, cerra RE2 y empeza de nuevo.")
#define T_STARTING SAYS("The headset is starting. Put it on now.", \
    "Arranca el visor. Ponetelo ahora.")
#define T_SHOWING SAYS("RE2 is in the headset. Turn both Sense controllers on to use your hands. L3 and R3 together: the menu, which also says what each button does.", \
    "RE2 ya se ve en el visor. Prende los dos Sense para usar tus manos. L3 y R3 juntos: el menu, que tambien dice que hace cada boton.")
#define T_ONLY_SCREEN SAYS("Could not take you inside the game: the big screen stays. The reason is in the report.", \
    "No pude meterte adentro del juego: queda la pantalla gigante. El motivo esta en el informe.")
#define T_RAYS SAYS("Ray tracing could not be turned off, and with it on you cannot go inside. Turn it off in Options, Graphics.", \
    "No pude apagar el trazado de rayos, y con el no te puedo meter adentro. Apagalo en Opciones, Graficos.")
#define T_SLOW SAYS("RE2 does not reach 90 frames per second: going on at 60. The headset turns off for a moment.", \
    "RE2 no llega a 90 cuadros por segundo: sigo a 60. El visor se apaga un momento.")
#define T_EYES SAYS("The headset does not see your eyes: the sharper part stays in the middle. Look at Settings, Accessories, PlayStation VR2, Eye Tracking.", \
    "El visor no ve tus ojos: la parte mas nitida queda en el medio. Mira en Ajustes, Accesorios, PlayStation VR2, el seguimiento ocular.")
#define T_NO_EYES SAYS("The picture cannot be made sharper where you look: it stays as it was. The reason is in the report.", \
    "No pude hacer la imagen mas nitida donde miras: queda como estaba. El motivo esta en el informe.")
#define T_FIRST SAYS("First person. The menu could not be opened: L3 and R3 together change the camera.", \
    "Primera persona. No pude abrir el menu: L3 y R3 juntos cambian de camara.")
#define T_THIRD SAYS("Third person. The menu could not be opened: L3 and R3 together change the camera.", \
    "Tercera persona. No pude abrir el menu: L3 y R3 juntos cambian de camara.")
#define T_HANDS SAYS("The arms do not go with your hands: they stay as the game has them. The reason is in the report.", \
    "Los brazos no funcionan con tus manos: siguen los del juego. El motivo esta en el informe.")
#define T_BOX SAYS("The item box has guns, ammunition and medicine to try. Open any of them.", \
    "El baul tiene armas, balas y curas para probar. Abri cualquiera.")
#define T_NO_BOX SAYS("The item box could not be filled. The reason is in the report.", \
    "No pude llenar el baul. El motivo esta en el informe.")
#define T_EJECT SAYS("First take the magazine out: your left hand at the butt, and its grip.", \
    "Primero saca el cargador: mano izquierda en la culata y su grip.")
#define T_RELEASE SAYS("First take the magazine out: with Circle, or your left hand at the butt and its grip.", \
    "Primero saca el cargador: con Circulo, o la mano izquierda en la culata y su grip.")
#define T_MAGAZINE SAYS("There is no magazine: your left hand at your belt, its grip, and take it to the gun.", \
    "Falta el cargador: mano izquierda en el cinturon, su grip, y llevalo hasta el arma.")
#define T_SLIDE SAYS("The slide has to be pulled: take it with the left grip, pull it back and let it go.", \
    "Falta tirar de la corredera: agarrala con el grip izquierdo, para atras y soltala.")
#define T_PUMP SAYS("It has to be pumped: with your left hand on the pump, back and forwards.", \
    "Falta bombear: con la mano izquierda en la bomba, para atras y para adelante.")
#define T_SHELLS SAYS("There are no shells: your left hand at your belt, its grip, and take one to the gun.", \
    "Sin cartuchos: mano izquierda en el cinturon, su grip, y lleva uno hasta el arma.")
#define T_OPEN SAYS("First open the gun: your left hand in the middle of it, and its grip.", \
    "Primero abri el arma: mano izquierda en el medio y su grip.")
#define T_CLOSE SAYS("The gun has to be closed: the left grip again, or a flick of the wrist.", \
    "Falta cerrar el arma: el grip izquierdo otra vez, o una sacudida de la muneca.")
#define T_UNLOCK SAYS("First open the gun: with Circle.", \
    "Primero abri el arma: con Circulo.")
#define T_FULL SAYS("The magazine before is still in the gun: Circle drops it, and the new one goes in.", \
    "El arma todavia tiene el cargador anterior: Circulo lo suelta, y entra el nuevo.")
#define T_EMPTY SAYS("You have no ammunition left for this gun.", \
    "No te queda municion para esta arma.")
#define T_NOTED SAYS("Marked in the report. When you close RE2 it is in /data/re2vr/re2vr.txt.", \
    "Anotado en el informe. Cuando cierres RE2 esta en /data/re2vr/re2vr.txt.")
#define T_WAYS SAYS("way 1 of 4: 90 frames", \
    "modo 1 de 4: 90 cuadros"), \
    SAYS("way 2 of 4: 90 frames, not blended with each other", \
    "modo 2 de 4: 90 cuadros, sin mezclarlos entre si"), \
    SAYS("way 3 of 4: 90 frames, drawn as RE2 does for the TV", \
    "modo 3 de 4: 90 cuadros, como dibuja RE2 en la TV"), \
    SAYS("way 4 of 4: 60 frames, as in version 5. The headset turns off for a moment", \
    "modo 4 de 4: 60 cuadros, como la version 5. El visor se apaga un momento")
#define T_CRASHED SAYS("RE2 crashed. The details are in", \
    "RE2 se cayo. El detalle esta en")
#define T_OTHER_BUILD SAYS("This is not the RE2 build that was analysed. The game was not touched.", \
    "No es la version de RE2 analizada. No se toco el juego.")
#define T_NOT_ALIKE SAYS("This RE2 is newer than the one that was analysed, and a part of it is not as expected. The game was not touched. Report:", \
    "Este RE2 es mas nuevo que el analizado, y una parte no es como esperaba. No se toco el juego. Pasame")
#define T_PICTURE SAYS("RE2's picture is not as expected. The game was not touched. Report:", \
    "La imagen de RE2 no es como esperaba. No se toco el juego. Pasame")
#define T_DIRTY SAYS("RE2 already has another mod loaded. Close it and repeat without other mods.", \
    "RE2 ya tiene otro mod cargado. Cerralo y repeti sin otros mods.")
#define T_FAILED SAYS("It could not start. The reason is in", \
    "No pudo arrancar. El motivo esta en")
#define T_OK SAYS("RE2 closed. The report is in", \
    "RE2 se cerro. El informe quedo en")
#define T_STOPPED SAYS("It stopped without a picture. The reason is in", \
    "Se detuvo sin imagen. El motivo esta en")
#define T_REFUSED SAYS("The console did not give the headset to the game. Close RE2 and repeat once. If it happens again, turn HDR and 120 Hz off in the console. Report:", \
    "La consola no le dio el visor al juego. Cerra RE2 y repeti una vez. Si vuelve a pasar, apaga HDR y 120 Hz en la consola y pasame")
#define T_HEADSET SAYS("No headset turned on. Turn it on before opening RE2. Details in", \
    "No encontre el visor prendido. Prendelo antes de abrir RE2. El detalle esta en")
#define T_MEMORY SAYS("RE2 left no memory for the headset. Close it and repeat once. Report:", \
    "RE2 no dejo memoria para el visor. Cerralo y repeti una vez. Si vuelve a pasar, pasame")
#define T_GAME_CLOSED SAYS("RE2 closed before it was in the headset. Report:", \
    "RE2 se cerro antes de verse en el visor. Pasame")
#define T_STUCK SAYS("It got stuck. Close RE2. Report:", \
    "Quedo trabado. Cerra RE2 y pasame")
