/* On-screen messages. Build with SPANISH=1 for the Spanish ones. */
#ifdef SPANISH
#define T_START "re2vrprobe %s: arranco, solo leo"
#define T_FAILED "re2vrprobe: no pude listar los procesos"
#define T_NO_GAME "re2vrprobe: no hay ningun juego de PS5 abierto"
#define T_NOT_SAVED "re2vrprobe: no pude guardar el informe en /data/re2vr"
#define T_PARTIAL "re2vrprobe: listo a medias con %s.\n%s"
#define T_DONE_VR "re2vrprobe: listo. %s esta usando el visor.\n%s"
#define T_DONE_FLAT "re2vrprobe: listo. %s no esta usando el visor.\n%s"
#else
#define T_START "re2vrprobe %s: started, read only"
#define T_FAILED "re2vrprobe: could not list the processes"
#define T_NO_GAME "re2vrprobe: no PS5 game is running"
#define T_NOT_SAVED "re2vrprobe: could not save the report in /data/re2vr"
#define T_PARTIAL "re2vrprobe: partly done with %s.\n%s"
#define T_DONE_VR "re2vrprobe: done. %s is using the headset.\n%s"
#define T_DONE_FLAT "re2vrprobe: done. %s is not using the headset.\n%s"
#endif
