/* ============================================================================
 *  autotest.h — Suite d'auto-tests matériels du SoC DE2-115 (appelée au boot)
 *
 *  Déclenchement : SW[4]=1 ou KEY[3] enfoncée au boot (voir bootloader.c).
 * ==========================================================================*/
#ifndef AUTOTEST_H
#define AUTOTEST_H

/* Lance la suite complète (ne retourne qu'après appui sur KEY[0]).
 * Résultats : VGA (rapport texte), HEX0=n° test, HEX1=statut, HEX2-3=détail,
 * LEDR bit i = test i en cours puis KO, LEDG bit i = test i OK. */
void autotest_run(void);

/* Variante pilotable par UART : wait_key=0 -> retour immédiat en fin de suite
 * (sans attendre KEY[0]), pour contrôle automatique headless. */
void autotest_run_ex(int wait_key);

/* Séquence caméra seule : image couleur -> bloc 1, image grise -> bloc 2,
 * textes -> bloc 3, affichage 2+3, dumps UART de chaque image. */
void autotest_cam(void);

/* Acquisition analyseur logique (1024 échantillons 16 voies) + dump UART
 * au format DUMP : "DUMP LA <count8> <size8>" + hex + "DUMP END SUM=...".
 * En mode LA_VGA_MODE (la_config.v) : bit0=clk bit1=HS bit2=blank bit3..5=R/G/B bit6=VS. */
void autotest_la_dump(void);       /* acquisition libre (LA_TRIG=31) */
void autotest_la_dump_trig(void);   /* trigger compilé (LA_TRIG_BIT de la_config.v) — ex: mode UART */

#endif /* AUTOTEST_H */
