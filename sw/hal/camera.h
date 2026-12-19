/* ============================================================================
 *  camera.h — Driver caméra D5M (OV5640) pour DE2-115 + PicoRV32 SoC
 *
 *  Capture d'images en SDRAM avec double buffering.
 *  Déclenchement : logiciel, GPIO (KEY[1]), ou timer.
 *
 *  Fonctions :
 *    - cam_init()                  : initialise le moteur de capture
 *    - cam_request_image()         : capture dans buffer 1 ou 2 (bloquant)
 *    - cam_wait_frame_done()       : attend la fin de trame (polling)
 *    - cam_get_status()            : lit le registre STATUS
 *    - rgb565_to_gray8()           : conversion RGB565 → gris 8 bits
 *    - cam_count_noise_pixels()    : compte pixels gris > seuil
 *    - cam_buffer_addr()           : adresse SDRAM d'un buffer
 * ==========================================================================*/
#ifndef CAMERA_H
#define CAMERA_H

#include <stdint.h>
#include <stdbool.h>
#include "de2115_regs.h"

/* ---- Constantes ---- */
#define CAM_DEFAULT_WIDTH   1280
#define CAM_DEFAULT_HEIGHT  960
#define CAM_DEFAULT_THRESHOLD 128

/* Numéros de buffer (1 = BUF0, 2 = BUF1) */
#define CAM_BUF_1   1
#define CAM_BUF_2   2

/* ---- API ---- */

/* Initialise le moteur de capture caméra.
 * width/height: résolution image (0 = défaut 1280x960).
 * BUF0 = SDRAM_BASE, BUF1 = SDRAM_BASE + width*height*2. */
void cam_init(uint16_t width, uint16_t height);

/* Configure la résolution (sans réinitialiser les buffers). */
void cam_set_resolution(uint16_t width, uint16_t height);

/* Demande une image dans le buffer 1 ou 2.
 * Déclenche un SW trigger, bloque jusqu'à frame_done.
 * Retourne l'adresse SDRAM du buffer contenant l'image. */
uint32_t cam_request_image(uint8_t buffer_num);

/* Déclenche une capture sans attendre (non bloquant).
 * Le résultat est signalé par IRQ_CAM_FRAME ou CAM_STAT_DONE. */
void cam_trigger_capture(uint8_t buffer_num);

/* Attend la fin de la trame en cours (polling, timeout ~2s).
 * Retourne true si frame_done, false si timeout. */
bool cam_wait_frame_done(void);

/* Lit le registre STATUS du moteur de capture. */
uint32_t cam_get_status(void);

/* Retourne true si une trame est en cours de capture. */
bool cam_is_busy(void);

/* Retourne l'index du dernier buffer écrit (0 ou 1). */
uint8_t cam_last_buffer(void);

/* Retourne l'adresse SDRAM du buffer 1 ou 2. */
uint32_t cam_buffer_addr(uint8_t buffer_num);

/* Retourne le nombre de trames capturées depuis le dernier reset. */
uint32_t cam_frame_count(void);

/* Active/désactive le déclenchement par GPIO (KEY[1]). */
void cam_enable_gpio_trigger(bool enable);

/* Active/désactive le déclenchement par timer. période_ms = période en ms. */
void cam_enable_timer_trigger(bool enable, uint32_t period_ms);

/* Convertit un pixel RGB565 en niveau de gris 8 bits.
 * Formule luminosité : Y = (77*R + 150*G + 29*B) >> 8 */
uint8_t rgb565_to_gray8(uint16_t rgb565);

/* Compte les pixels dont le niveau de gris > threshold dans un buffer SDRAM.
 * buffer_num: CAM_BUF_1 ou CAM_BUF_2.
 * threshold: seuil de bruit (défaut CAM_DEFAULT_THRESHOLD = 128).
 * Retourne le nombre de pixels dépassant le seuil. */
uint32_t cam_count_noise_pixels(uint8_t buffer_num, uint8_t threshold);

/* Compte les pixels bruyants avec seuil par défaut (128). */
uint32_t cam_count_noise_default(uint8_t buffer_num);

/* Convertit une image RGB565 en niveaux de gris 8 bits in-place.
 * Le buffer SDRAM est écrasé: chaque mot 32 bits (2 pixels RGB565)
 * devient 2 octets gris (1 mot 32 bits = 4 octets gris, mais on
 * stocke 2 gris par mot 16 bits... simplification: 1 pixel gris = 1 octet,
 * on réécrit le buffer en 8 bits par pixel).
 * Retourne le nombre de pixels convertis. */
uint32_t cam_convert_to_gray8(uint8_t buffer_num);

#endif /* CAMERA_H */
