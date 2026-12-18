/* ============================================================================
 *  font8x8.h — Police ASCII 8x8 (256 caractères, 8 octets par caractère)
 *  Chaque caractère = 8 lignes de 8 pixels, bit 7 = pixel gauche.
 *  Stockée en flash/ROM → copiée en BRAM au boot pour accès rapide.
 * ==========================================================================*/
#ifndef FONT8X8_H
#define FONT8X8_H

#include <stdint.h>

/* Police 8x8 complète (256 caractères) — données générées ou extraites
 * d'une police standard (ex: font8x8_basic de dhepper/font8x8).
 * Ici on déclare le tableau externe ; le contenu complet fait 2048 octets.
 */
extern const uint8_t font8x8[256][8];

/* Version réduite : seulement ASCII imprimable 32-127 (96 caractères × 8 = 768 octets) */
extern const uint8_t font8x8_ascii[96][8];

#endif /* FONT8X8_H */
