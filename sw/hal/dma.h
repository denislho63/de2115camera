/* ============================================================================
 *  dma.h — HAL du DMA à transferts exclusifs (dma_xfer, registres 0x2000_00C0)
 *
 *  Pendant un transfert, la source et la cible sont verrouillées : tout accès
 *  CPU à une ressource verrouillée est suspendu par le HW (bus_ready=0).
 *  Lire REG_DMA2_LOCKS permet de connaître les verrouillages courants et de
 *  travailler dans une BRAM libre (ex: BRAM0..3 @ 0x4000_0000).
 *
 *  Conflit caméra/SDRAM géré par le HW :
 *   - pas de capture déclenchable tant que le DMA verrouille la SDRAM ;
 *   - pas de transfert DMA SDRAM démarré tant que la caméra est en cycle de
 *     lecture (demande -> fin d'écriture SDRAM) : STATUS bit3=wait_cam.
 * ==========================================================================*/
#ifndef DE2115_DMA_H
#define DE2115_DMA_H

#include <stdint.h>
#include "de2115_regs.h"

/* Démarre un transfert (non bloquant). Retourne 0 si lancé, -1 si invalide.
 * op : DMA2_OP_* ; src/dst : adresses octets ; len : octets SOURCE
 * (multiple de 8 pour les conversions RGB565 -> 8 bits). */
int  dma2_start(uint8_t op, uint32_t src, uint32_t dst, uint32_t len);

/* Bloque jusqu'à la fin du transfert (STATUS done ou error). */
void dma2_wait(void);

/* 0 si terminé OK, 1 si erreur HW, -1 si encore busy (timeout). */
int  dma2_poll(uint32_t timeout_loops);

/* Verrouillages courants (REG_DMA2_LOCKS) : DMA2_LOCK_* */
uint32_t dma2_locks(void);

/* Transfert bloquant complet : start + wait. */
void dma2_xfer(uint8_t op, uint32_t src, uint32_t dst, uint32_t len);

/* ---- Dump UART système (460800) : validation de blocs de données ----
 * Protocole texte, 1 dump = :
 *   "DUMP <SRC> <addr-hex8> <size-hex8>\n"
 *   lignes de 16 octets en hex (32 caractères) par ligne
 *   "DUMP END SUM=<somme des octets, hex8>\n"
 * SRC = BRAM (lecture directe), SDRAM ou SRAM (copie d'abord par DMA
 * dans les blocs BRAM 0..3, par paquets de 8 Ko max, puis dump).
 * Retour : 0 si OK, -1 si erreur (paramètre ou DMA). */
int dump_uart_bram(uint32_t bram_addr, uint32_t size);
int dump_uart_bram_sdram(uint32_t sdram_addr, uint32_t size);  /* DMA SD->BRAM  (op 5) puis dump */
int dump_uart_bram_sram(uint32_t sram_addr, uint32_t size);    /* DMA SRAM->BRAM (op 8) puis dump */

#endif /* DE2115_DMA_H */
