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

#define HMI_BASE        0x20000000u
#define UART_APP_BASE   0x20000010u
#define I2C_M_BASE      0x20000020u
#define I2C_S_BASE      0x20000030u
#define SPI_M_BASE      0x20000040u
#define SPI_S_BASE      0x20000050u
#define DMA_BASE        0x20000060u
#define TIMER_BASE      0x200000A0u
#define SD_BASE         0x20000200u
#define UART_SYS_BASE   0x20000300u
#define IRQ_BASE        0x20000400u
#define IRQ_TIMER_BASE  0x20000440u
#define IRQ_GPIO_BASE   0x20000480u
#define VGA_DMA_BASE    0x200000B0u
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

/* ---- DMA engine ---- */
#define REG_DMA_DESC    (*(volatile uint32_t *)(DMA_BASE + 0x00))
#define REG_DMA_CTRL    (*(volatile uint32_t *)(DMA_BASE + 0x04))
#define REG_DMA_STAT    (*(volatile uint32_t *)(DMA_BASE + 0x08))
#define REG_DMA_PROG    (*(volatile uint32_t *)(DMA_BASE + 0x0C))

/* ---- SD boot reader ---- */
#define REG_SD_CTRL     (*(volatile uint32_t *)(SD_BASE + 0x00))
#define REG_SD_STAT     (*(volatile uint32_t *)(SD_BASE + 0x04))
#define REG_SD_ADDR     (*(volatile uint32_t *)(SD_BASE + 0x08))
#define REG_SD_LEN      (*(volatile uint32_t *)(SD_BASE + 0x0C))
#define REG_SD_DST      (*(volatile uint32_t *)(SD_BASE + 0x14))

/* ---- VGA DMA (SDRAM→SRAM fill) ---- */
#define REG_VGA_DMA_SRC  (*(volatile uint32_t *)(VGA_DMA_BASE + 0x00))
#define REG_VGA_DMA_DST  (*(volatile uint32_t *)(VGA_DMA_BASE + 0x04))
#define REG_VGA_DMA_LEN  (*(volatile uint32_t *)(VGA_DMA_BASE + 0x08))
#define REG_VGA_DMA_CTRL (*(volatile uint32_t *)(VGA_DMA_BASE + 0x0C))
#define REG_VGA_DMA_STAT (*(volatile uint32_t *)(VGA_DMA_BASE + 0x10))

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
#define CAM_ENG_BASE    0x20000720u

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

/* ---- DMA types ---- */
#define DMA_T_SDRAM     0x0
#define DMA_T_SDCARD    0x1
#define DMA_T_BRAM0     0x2
#define DMA_T_BRAM1     0x3
#define DMA_T_BRAM2     0x4
#define DMA_T_BRAM3     0x5
#define DMA_T_BRAM_MAIN 0x6

/* ---- DMA descriptor ---- */
typedef struct {
    uint32_t src_addr;
    uint32_t dst_addr;
    uint32_t length;
    uint32_t ctrl;       /* [7:4]=src_type, [11:8]=dst_type */
    uint32_t next;
} dma_desc_t;

#endif /* DE2115_REGS_H */
