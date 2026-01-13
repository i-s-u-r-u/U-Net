## conv3x3_ip

Run a design simulation in ml-hw-lib

eg: conv3x3_ip

Go to conv3x3 folder and use the following commands for simulation

If you need to simulate `conv3x3_ip` module alone in command line mode

```
make 
```
If you need to simulate `conv3x3_axis` module in CLI

```
make TOP=conv3x3_axis
```

If you need to simulate conv3x3 with DSP unit

```
make TOP=conv3x3_axis USE_DSP=1
```

If you also need to use GUI for waveform viewing with any of the above commands

```
make TOP=conv3x3_axis USE_DSP=1 GUI=1
```

Additional Testbenches

Control Interface
```
make TOP=control_s_axi
```
AXI MM2S Read Master - Kernel
```
make TOP=conv3x3_kernel
```
AXI MM2S Read Master - Input
```
make TOP=conv3x3_in_vec
```
```
make TOP=axi_read_master
```
AXI S2MM Write Master - Output
```
make TOP=conv3x3_out_vec
```
```
make TOP=axi_write_master
```

conv3x3_ip architecture

```
+----------------+       +----------------+       +---------------+
| Memory         |       | DMA Controller |       | Convolution IP |
|                |       |                |       |               |
| Kernel Data ---|------>| MM2S Channel 0 |------>| Kernel FIFO   |
|                |       |                |       |               |
| Image Data ----|------>| MM2S Channel 1 |------>| Image FIFO    |
|                |       |                |       |               |
| Processed Data |<------| S2MM Channel   |<------| Output FIFO   |
+----------------+       +----------------+       +---------------+
```