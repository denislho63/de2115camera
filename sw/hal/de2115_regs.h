/* ============================================================================
 *  de2115_regs.h — Définitions memory-mapped de tous les registres DE2-115
 *  pour le SoC PicoRV32.
 * ==========================================================================*/
#ifndef DE2115_REGS_H
#define DE2115_REGS_H

#include <stdint.h>

/* ---- Base addresses ---- */
#define BRAM_BASE       0x00000000u
#define SDRAM_BASE      0x10000000u
#define SDRAM_SIZE      0x01000000u   /* 16 MB utilisés */
#define SRAM_BASE       0x50000000u   /* SRAM 1 Mo (frame buffer VGA 8 bpp + CPU) */

#define HMI_BASE        0x20000000u
#define UART_APP_BASE   0x20000010u
#define I2C_M_BASE      0x20000020u
#define I2C_S_BASE      0x20000030u
#define SPI_M_BASE      0x20000040u
#define SPI_S_BASE      0x20000050u
#define VGA_CTRL_BASE   0x20000080u   /* VGA 8bpp : [2:0]=vmode {b3,b2,b1}, [8]=lock SRAM */
#define TIMER_BASE      0x200000A0u
#define SD_BASE         0x20000200u
#define UART_SYS_BASE   0x20000300u
#define IRQ_BASE        0x20000400u
#define IRQ_TIMER_BASE  0x20000440u
#define IRQ_GPIO_BASE   0x20000480u
/* 0x2000_00B0 libéré (ancien dma_sram_fill retiré, remplacé par DMA2 op SD->SRAM) */
/* ---- Hôte PS/2 dual (clavier + souris) ---- */
#define PS2_BASE        0x200000E0u   /* 2 canaux de 16 octets : ch = bit4 de l'offset */
#define PS2_CH_STRIDE   0x10u
#define PS2_CH_KB       0u            /* canal 0 : PS2_CLK/PS2_DAT (G6/H5) */
#define PS2_CH_MS       1u            /* canal 1 : PS2_CLK2/PS2_DAT2 (G5/F5) */
#define REG_PS2_CTRL(ch)    (*(volatile uint32_t *)(PS2_BASE + (ch)*PS2_CH_STRIDE + 0x00))
#define REG_PS2_STATUS(ch)  (*(volatile uint32_t *)(PS2_BASE + (ch)*PS2_CH_STRIDE + 0x04))
#define REG_PS2_RX(ch)      (*(volatile uint32_t *)(PS2_BASE + (ch)*PS2_CH_STRIDE + 0x08))
#define REG_PS2_TX(ch)      (*(volatile uint32_t *)(PS2_BASE + (ch)*PS2_CH_STRIDE + 0x0C))
/* CTRL : bit0=rx_en, bit1=irq_en, bit2=tx_go (envoie TX_DATA, auto-clear) */
#define PS2_CTRL_RX_EN   (1u << 0)
#define PS2_CTRL_IRQ_EN  (1u << 1)
#define PS2_CTRL_TX_GO   (1u << 2)
/* STATUS : bit0=rx_valid, bit1=overrun, bit2=tx_busy, bit3=frame_err, bit4=clk, bit5=dat, [15:8]=count */
#define PS2_STAT_RX_VALID  (1u << 0)
#define PS2_STAT_OVERRUN   (1u << 1)
#define PS2_STAT_TX_BUSY   (1u << 2)
#define PS2_STAT_FRAME_ERR (1u << 3)
#define PS2_STAT_RX_COUNT  (0xFFu << 8)
#define USB_DEV_BASE    0x20000500u   /* CY7C67200 USB Device (HPI) */
#define LCD_BASE        0x20000600u   /* LCD 16x2 HD44780 */
#define CAM_D5M_BASE    0x20000700u   /* Caméra D5M OV5640 (ccd_capture + raw2rgb + SCCB) */

/* ---- BRAM blocks (4 × 8 KB) ---- */
#define BRAM0_BASE      0x40000000u
#define BRAM1_BASE      0x40002000u
#define BRAM2_BASE      0x40004000u
#define BRAM3_BASE      0x40006000u
#define BRAM_BLOCK_SIZE 0x2000u       /* 8 KB */

/* ---- HMI registers ---- */
#define REG_HEX         (*(volatile uint32_t *)(HMI_BASE + 0x00))
#define REG_LEDR        (*(volatile uint32_t *)(HMI_BASE + 0x04))
#define REG_LEDG        (*(volatile uint32_t *)(HMI_BASE + 0x08))
#define REG_KEY         (*(volatile uint32_t *)(HMI_BASE + 0x0C))
#define REG_SW          (*(volatile uint32_t *)(HMI_BASE + 0x10))
#define REG_KEY_EDGE    (*(volatile uint32_t *)(HMI_BASE + 0x14))
#define REG_KEY_RAW     (*(volatile uint32_t *)(HMI_BASE + 0x18))
#define REG_HMI_CTRL    (*(volatile uint32_t *)(HMI_BASE + 0x1C))

/* ---- UART (app) registers ---- */
#define REG_UART_DATA   (*(volatile uint32_t *)(UART_APP_BASE + 0x00))
#define REG_UART_STAT   (*(volatile uint32_t *)(UART_APP_BASE + 0x04))
#define REG_UART_CTRL   (*(volatile uint32_t *)(UART_APP_BASE + 0x08))

/* ---- UART système 460800 bauds ---- */
#define REG_UART_SYS_DATA  (*(volatile uint32_t *)(UART_SYS_BASE + 0x00))
#define REG_UART_SYS_STAT  (*(volatile uint32_t *)(UART_SYS_BASE + 0x04))
#define REG_UART_SYS_CTRL  (*(volatile uint32_t *)(UART_SYS_BASE + 0x08))

/* ---- I2C master ---- */
#define REG_I2CM_CTRL   (*(volatile uint32_t *)(I2C_M_BASE + 0x00))
#define REG_I2CM_ADDR   (*(volatile uint32_t *)(I2C_M_BASE + 0x04))
#define REG_I2CM_DATA   (*(volatile uint32_t *)(I2C_M_BASE + 0x08))
#define REG_I2CM_STAT   (*(volatile uint32_t *)(I2C_M_BASE + 0x0C))

/* ---- I2C slave ---- */
#define REG_I2CS_ADDR   (*(volatile uint32_t *)(I2C_S_BASE + 0x00))
#define REG_I2CS_TX     (*(volatile uint32_t *)(I2C_S_BASE + 0x04))
#define REG_I2CS_RX     (*(volatile uint32_t *)(I2C_S_BASE + 0x08))
#define REG_I2CS_STAT   (*(volatile uint32_t *)(I2C_S_BASE + 0x0C))

/* ---- SPI master ---- */
#define REG_SPIM_CTRL   (*(volatile uint32_t *)(SPI_M_BASE + 0x00))
#define REG_SPIM_DATA   (*(volatile uint32_t *)(SPI_M_BASE + 0x04))
#define REG_SPIM_STAT   (*(volatile uint32_t *)(SPI_M_BASE + 0x08))

/* ---- SPI slave ---- */
#define REG_SPIS_TX     (*(volatile uint32_t *)(SPI_S_BASE + 0x00))
#define REG_SPIS_RX     (*(volatile uint32_t *)(SPI_S_BASE + 0x04))
#define REG_SPIS_STAT   (*(volatile uint32_t *)(SPI_S_BASE + 0x08))

/* ---- SD boot reader ---- */
#define REG_SD_CTRL     (*(volatile uint32_t *)(SD_BASE + 0x00))
#define REG_SD_STAT     (*(volatile uint32_t *)(SD_BASE + 0x04))
#define REG_SD_ADDR     (*(volatile uint32_t *)(SD_BASE + 0x08))
#define REG_SD_LEN      (*(volatile uint32_t *)(SD_BASE + 0x0C))
#define REG_SD_DST      (*(volatile uint32_t *)(SD_BASE + 0x14))

/* ---- VGA control (frame buffer 8 bpp, 4 blocs SRAM) ---- */
#define REG_VGA_CTRL     (*(volatile uint32_t *)(VGA_CTRL_BASE + 0x00))  /* [2:0]=vmode {b3,b2,b1}, [8]=lock */
/* vmode : 001=bloc1 RGB8 | 010=bloc2 gris | 100=bloc3 RGB8 | 101=bloc1+bloc3 | 110=bloc2+bloc3 (0xDB=transparent) */

/* ---- IRQ controller ---- */
#define REG_IRQ_STATUS  (*(volatile uint32_t *)(IRQ_BASE + 0x00))
#define REG_IRQ_ENABLE  (*(volatile uint32_t *)(IRQ_BASE + 0x04))
#define REG_IRQ_CLEAR   (*(volatile uint32_t *)(IRQ_BASE + 0x08))
#define REG_IRQ_RAW     (*(volatile uint32_t *)(IRQ_BASE + 0x0C))
#define REG_IRQ_ACTIVE  (*(volatile uint32_t *)(IRQ_BASE + 0x10))

/* Timers (4 × 32 bits) */
#define REG_TIMER_VALUE(n)   (*(volatile uint32_t *)(IRQ_TIMER_BASE + (n)*0x10 + 0x00))
#define REG_TIMER_COMPARE(n)   (*(volatile uint32_t *)(IRQ_TIMER_BASE + (n)*0x10 + 0x04))
#define REG_TIMER_CTRL(n)      (*(volatile uint32_t *)(IRQ_TIMER_BASE + (n)*0x10 + 0x08))
#define REG_TIMER_IRQ(n)       (*(volatile uint32_t *)(IRQ_TIMER_BASE + (n)*0x10 + 0x0C))

/* GPIO IRQ edge */
#define REG_GPIO_IRQ_IN     (*(volatile uint32_t *)(IRQ_GPIO_BASE + 0x00))
#define REG_GPIO_EDGE_CFG   (*(volatile uint32_t *)(IRQ_GPIO_BASE + 0x04))

/* ---- USB Device (CY7C67200) registers ---- */
#define REG_USB_CTRL     (*(volatile uint32_t *)(USB_DEV_BASE + 0x00))  /* bit0=init, bit1=tx_start */
#define REG_USB_STAT     (*(volatile uint32_t *)(USB_DEV_BASE + 0x04))  /* bit0=busy, bit1=rx_valid, bit2=tx_done, bit3=connected */
#define REG_USB_TX_DATA  (*(volatile uint32_t *)(USB_DEV_BASE + 0x08))  /* octet à envoyer (W) */
#define REG_USB_RX_DATA  (*(volatile uint32_t *)(USB_DEV_BASE + 0x0C))  /* octet reçu (R) */
#define REG_USB_TX_LEN   (*(volatile uint32_t *)(USB_DEV_BASE + 0x10))  /* nombre d'octets TX */
#define REG_USB_RX_LEN   (*(volatile uint32_t *)(USB_DEV_BASE + 0x14))  /* nombre d'octets RX */

/* ---- LCD HD44780 registers ---- */
#define REG_LCD_DATA  (*(volatile uint32_t *)(LCD_BASE + 0x00))  /* caractère (W) */
#define REG_LCD_CMD   (*(volatile uint32_t *)(LCD_BASE + 0x04))  /* commande HD44780 (W) */
#define REG_LCD_POS   (*(volatile uint32_t *)(LCD_BASE + 0x08))  /* position curseur (W) */
#define REG_LCD_CTRL  (*(volatile uint32_t *)(LCD_BASE + 0x0C))  /* clear/home/init (W) */
#define REG_LCD_STAT  (*(volatile uint32_t *)(LCD_BASE + 0x04))  /* busy (R) */

/* ---- Caméra D5M (OV5640) registers ---- */
#define REG_CAM_CTRL       (*(volatile uint32_t *)(CAM_D5M_BASE + 0x00))  /* bit0=start, bit1=reset, bit2=snapshot */
#define REG_CAM_STATUS     (*(volatile uint32_t *)(CAM_D5M_BASE + 0x04))  /* bit0=busy, bit1=frame_done, bit2=init_done */
#define REG_CAM_WIDTH      (*(volatile uint32_t *)(CAM_D5M_BASE + 0x08))  /* largeur active (640) */
#define REG_CAM_HEIGHT     (*(volatile uint32_t *)(CAM_D5M_BASE + 0x0C))  /* hauteur active (480) */
#define REG_CAM_FRAME_ADDR (*(volatile uint32_t *)(CAM_D5M_BASE + 0x10))  /* adresse SDRAM frame buffer */
#define REG_CAM_PIXEL      (*(volatile uint32_t *)(CAM_D5M_BASE + 0x14))  /* dernier pixel RGB565 (R) */
#define REG_CAM_LINE_CNT   (*(volatile uint32_t *)(CAM_D5M_BASE + 0x18))  /* compteur lignes (R) */
#define REG_CAM_FRAME_CNT  (*(volatile uint32_t *)(CAM_D5M_BASE + 0x1C))  /* compteur trames (R) */
#define REG_CAM_I2C_CTRL   (*(volatile uint32_t *)(CAM_D5M_BASE + 0x40))  /* config SCCB */
#define REG_CAM_I2C_STAT   (*(volatile uint32_t *)(CAM_D5M_BASE + 0x4C))  /* status SCCB */

/* ---- Caméra capture engine (SDRAM double buffer) ---- */
#define CAM_ENG_BASE    0x20000800u

#define REG_CAM_ENG_CTRL      (*(volatile uint32_t *)(CAM_ENG_BASE + 0x00))  /* bit0=start, bit1=sw_trig, bit2=timer, bit3=gpio, bit4=single */
#define REG_CAM_ENG_STATUS    (*(volatile uint32_t *)(CAM_ENG_BASE + 0x04))  /* bit0=armed, bit1=busy, bit2=done, bit3=buf_idx, bit4=gpio_lvl */
#define REG_CAM_ENG_WIDTH     (*(volatile uint32_t *)(CAM_ENG_BASE + 0x08))
#define REG_CAM_ENG_HEIGHT    (*(volatile uint32_t *)(CAM_ENG_BASE + 0x0C))
#define REG_CAM_ENG_BUF0      (*(volatile uint32_t *)(CAM_ENG_BASE + 0x10))  /* adresse SDRAM buffer 0 */
#define REG_CAM_ENG_BUF1      (*(volatile uint32_t *)(CAM_ENG_BASE + 0x14))  /* adresse SDRAM buffer 1 */
#define REG_CAM_ENG_TIMER     (*(volatile uint32_t *)(CAM_ENG_BASE + 0x18))  /* période ms */
#define REG_CAM_ENG_FRAME_CNT (*(volatile uint32_t *)(CAM_ENG_BASE + 0x1C))  /* compteur trames (RO) */

/* Bits CAM_ENG_CTRL */
#define CAM_CTRL_START      (1u << 0)
#define CAM_CTRL_SW_TRIG    (1u << 1)
#define CAM_CTRL_TIMER_EN   (1u << 2)
#define CAM_CTRL_GPIO_EN    (1u << 3)
#define CAM_CTRL_SINGLE     (1u << 4)

/* Bits CAM_ENG_STATUS */
#define CAM_STAT_ARMED      (1u << 0)
#define CAM_STAT_BUSY       (1u << 1)
#define CAM_STAT_DONE       (1u << 2)
#define CAM_STAT_BUF_IDX    (1u << 3)
#define CAM_STAT_GPIO_LVL   (1u << 4)

/* ---- IRQ numbers ---- */
#define IRQ_TIMER0      0
#define IRQ_TIMER1      1
#define IRQ_TIMER2      2
#define IRQ_TIMER3      3
#define IRQ_GPIO_R0     4
#define IRQ_GPIO_R1     5
#define IRQ_GPIO_R2     6
#define IRQ_GPIO_R3     7
#define IRQ_GPIO_F0     8
#define IRQ_GPIO_F1     9
#define IRQ_GPIO_F2     10
#define IRQ_GPIO_F3     11
#define IRQ_VGA_VSYNC   12
#define IRQ_UART_SYS_RX 13
#define IRQ_DMA_DONE    14
#define IRQ_SD          15
#define IRQ_I2C_M       16
#define IRQ_I2C_S       17
#define IRQ_SPI_M       18
#define IRQ_SPI_S       19
#define IRQ_UART_APP_RX 20
#define IRQ_IMAGE       21
#define IRQ_USB_DEV     22   /* CY7C67200 USB device (RX/TX) */
#define IRQ_CAM_FRAME   23   /* D5M frame done */
#define IRQ_PS2         24   /* hôte PS/2 : octet reçu (FIFO) */

/* ---- DMA exclusif (dma_xfer @ 0x2000_00C0, seul DMA du SoC) : transferts à source/cible verrouillées ---- */
#define DMA2_BASE       0x200000C0u
#define REG_DMA2_SRC    (*(volatile uint32_t *)(DMA2_BASE + 0x00))  /* adresse source (octets) */
#define REG_DMA2_DST    (*(volatile uint32_t *)(DMA2_BASE + 0x04))  /* adresse destination (octets) */
#define REG_DMA2_LEN    (*(volatile uint32_t *)(DMA2_BASE + 0x08))  /* taille octets SOURCE */
#define REG_DMA2_CTRL   (*(volatile uint32_t *)(DMA2_BASE + 0x0C))  /* bit0=start, bit1=irq_en, [7:4]=op */
#define REG_DMA2_STAT   (*(volatile uint32_t *)(DMA2_BASE + 0x10))  /* RO: bit0=busy bit1=done bit2=error bit3=wait_cam */
#define REG_DMA2_PROG   (*(volatile uint32_t *)(DMA2_BASE + 0x14))  /* RO: octets source consommés */
#define REG_DMA2_LOCKS  (*(volatile uint32_t *)(DMA2_BASE + 0x18))  /* RO: bit0=sdram bit1=sram bit2=bram bit3=dma_busy bit4=cam_busy */

/* CTRL */
#define DMA2_CTRL_START   (1u << 0)
#define DMA2_CTRL_IRQ_EN  (1u << 1)
#define DMA2_OP(op)       ((uint32_t)(op) << 4)

/* Ops DMA2 (bits [7:4] de CTRL) */
#define DMA2_OP_SD_SD       0x0u   /* SDRAM -> SDRAM (copie) */
#define DMA2_OP_SD_SD_RGB8  0x1u   /* SDRAM -> SDRAM, RGB565 -> RGB8 RRRGGGBB */
#define DMA2_OP_SD_SD_GRAY  0x2u   /* SDRAM -> SDRAM, RGB565 -> gris 8 bits */
#define DMA2_OP_SD_SRAM     0x3u   /* SDRAM -> SRAM */
#define DMA2_OP_SRAM_SD     0x4u   /* SRAM -> SDRAM */
#define DMA2_OP_SD_BRAM     0x5u   /* SDRAM -> BRAM (blocs 0x4000_0000) */
#define DMA2_OP_BRAM_SD     0x6u   /* BRAM -> SDRAM */
#define DMA2_OP_BRAM_SRAM   0x7u   /* BRAM -> SRAM */
#define DMA2_OP_SRAM_BRAM   0x8u   /* SRAM -> BRAM */

/* STATUS */
#define DMA2_STAT_BUSY     (1u << 0)
#define DMA2_STAT_DONE     (1u << 1)
#define DMA2_STAT_ERROR    (1u << 2)
#define DMA2_STAT_WAIT_CAM (1u << 3)

/* LOCKS */
#define DMA2_LOCK_SDRAM    (1u << 0)   /* SDRAM verrouillée (DMA ou caméra) */
#define DMA2_LOCK_SRAM     (1u << 1)   /* SRAM verrouillée (DMA ou VGA lock) */
#define DMA2_LOCK_BRAM     (1u << 2)   /* BRAM verrouillée (DMA) */
#define DMA2_LOCK_DMA_BUSY (1u << 3)
#define DMA2_LOCK_CAM_BUSY (1u << 4)

#endif /* DE2115_REGS_H */
