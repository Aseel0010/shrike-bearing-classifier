#include <stdio.h>
#include "pico/stdlib.h"
#include "pico/stdio_usb.h"
#include "hardware/spi.h"
#include "hardware/clocks.h"
#include "fixtures.h"

static unsigned char transfer(unsigned char cmd, unsigned char value) {
    unsigned char tx[2] = {cmd,value}, rx[2];
    gpio_put(1,0);
    busy_wait_us_32(2);
    spi_write_read_blocking(spi0,tx,rx,2);
    busy_wait_us_32(2);
    gpio_put(1,1);
    busy_wait_us_32(2);
    return rx[1];
}

static bool fpga(const int *x, int *scores) {
    for (int i=0;i<4;i++) transfer(72+i,x[i]);
    transfer(0x70,0);
    absolute_time_t deadline = make_timeout_time_ms(20);
    while (!(transfer(0x80,0)&2))
        if (time_reached(deadline)) { puts("FAIL FPGA ready timeout"); return false; }
    for (int j=0;j<2;j++) {
        uint32_t word=0;
        for (int i=0;i<4;i++)
            word |= (uint32_t)transfer(0x81+4*j+i,0) << (8*i);
        scores[j]=(int32_t)word;
    }
    return true;
}

static bool cpu(const int *x, int *scores) {
    int hidden[4];
    for (int n=0;n<6;n++) {
        const int *inputs=n<4 ? x : hidden;
        int acc=neuron[n][4];
        for (int i=0;i<4;i++) acc+=neuron[n][i]*inputs[i];
        if (n<4) {
            int activation=acc<=0 ? 0 : (acc+4096)/8192;
            hidden[n]=activation>127 ? 127 : activation;
        } else scores[n-4]=acc;
    }
    return true;
}

typedef bool (*inference)(const int *,int *);
static bool measure(const char *name,inference run,int batch,uint32_t baud) {
    int result[16][2];
    uint64_t elapsed=0;
    for (int k=0;k<240;k+=batch) {
        uint64_t start=time_us_64();
        for (int i=0;i<batch;i++)
            if (!run(vectors[k+i],result[i])) return false;
        elapsed+=time_us_64()-start;
        for (int i=0;i<batch;i++)
            for (int j=0;j<2;j++)
                if (result[i][j]!=vectors[k+i][4+j]) {
                    printf("FAIL %s record %d score %d\n",name,k+i,j);
                    return false;
                }
    }
    printf("%s batch %d baud %u total_us %llu correct 240\n",name,batch,
           (unsigned)baud,(unsigned long long)elapsed);
    return true;
}

// Configuration sequence per Vicharak ShrikeFlash, outside timed calls.
extern const unsigned char image[], image_end[];
static void configure_fpga(void) {
    gpio_init(13);
    gpio_init(12);
    gpio_put(1,0);
    gpio_set_dir(13,GPIO_OUT);
    gpio_set_dir(12,GPIO_OUT);
    sleep_ms(100);
    gpio_put(13,1);
    gpio_put(12,1);
    sleep_ms(600);
    gpio_put(1,1);
    sleep_ms(2);
    spi_set_baudrate(spi0,1600000);
    gpio_put(1,0);
    spi_write_blocking(spi0,image,image_end-image);
    gpio_put(1,1);
    sleep_ms(100);
}

int main(void) {
    stdio_init_all();
    while (!stdio_usb_connected()) sleep_ms(20);
    printf("sys_hz %u\n",(unsigned)clock_get_hz(clk_sys));
    if (!measure("cpu",cpu,1,0) || !measure("cpu",cpu,16,0)) return 1;
    gpio_init(1); gpio_put(1,1); gpio_set_dir(1,GPIO_OUT);
    gpio_init(14); gpio_put(14,0); gpio_set_dir(14,GPIO_OUT);
    spi_init(spi0,10000);
    spi_set_format(spi0,8,SPI_CPOL_0,SPI_CPHA_0,SPI_MSB_FIRST);
    gpio_set_function(0,GPIO_FUNC_SPI); gpio_set_function(2,GPIO_FUNC_SPI);
    gpio_set_function(3,GPIO_FUNC_SPI);
    puts("Configuring embedded p11_fp16.bin");
    configure_fpga();
    sleep_ms(10); gpio_put(14,1); sleep_ms(10);
    const uint rates[]={10000,100000,500000,1000000,2000000};
    for (unsigned r=0;r<sizeof(rates)/sizeof(rates[0]);r++) {
        uint actual=spi_set_baudrate(spi0,rates[r]);
        unsigned id=transfer(0x8a,0);
        printf("SPI %u ID 0x%02x expected 0xb1\n",actual,id);
        if (id!=0xb1) {puts("FAIL image ID");return 1;}
        for (unsigned i=0;i<sizeof(params);i++) transfer(i,params[i]);
        for (unsigned i=0;i<sizeof(params);i++) {
            transfer(0x78,i);
            if (transfer(0x89,0)!=params[i]) {puts("FAIL RAM");return 1;}
        }
        if (!measure("fpga",fpga,1,actual) || !measure("fpga",fpga,16,actual))
            return 1;
    }
    puts("BENCH PASS");
    stdio_flush();
    while (true) sleep_ms(100);
}
