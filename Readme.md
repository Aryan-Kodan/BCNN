# Low Power BCNN ASIC Accelerator

A modular and scalable **Binary Convolutional Neural Network (BCNN)** accelerator designed in **Verilog HDL** for low-power and high-throughput **ASIC-based edge-AI inference**.

The proposed architecture utilizes:

- **XNOR–Popcount computation**
- **4-Way Parallel Processing**
- **Deep Pipelining**
- **Clock Gating**
- **Threshold-based Binary Activation**

to achieve high computational efficiency while minimizing silicon area and power consumption.

---

# Project Highlights

- Designed fully modular RTL architecture in Verilog HDL
- Eliminated MAC operations using binary XNOR–Popcount logic
- Implemented scalable and reusable convolution pipeline
- Verified functionality using ModelSim testbenches
- Exported convolution and threshold outputs to CSV files
- Visualized feature maps using Python
- Synthesized design using Cadence Genus
- Achieved:
  - **3.04 GOPS throughput**
  - **~2.985 mW power**
  - **1.02 TOPS/W efficiency**

---

# Architecture Overview

The BCNN pipeline consists of the following stages:

## 1. Patch Extractor
- Generates 3×3 sliding window patches
- Uses line-buffered streaming architecture

## 2. XNOR–Popcount Engine
- Replaces conventional multipliers
- Performs efficient binary convolution

## 3. Threshold Activation Unit
- Converts popcount output into binary activation
- Adjustable thresholds (3–5)

## 4. Parallel Processing Lanes
- 4-way parallel architecture
- Improves throughput significantly

## 5. Controller & Pipeline Logic
- Handles synchronization and streaming flow
- Supports pipelined execution and clock gating

---

# File Structure

```text
FINAL/
│
├── Code/
│   └── BCNN_TOP.v
│
├── Genus Reports/
│   ├── area_optimised.rpt
│   ├── power_optimised.rpt
│   └── timing_optimised.rpt
│
├── Images/
│   ├── 0_thresh3.png
│   ├── 0_thresh5.png
│   ├── 1_thresh5.png
│   ├── 2_thresh5.png
│   ├── 3_thresh5.png
│   ├── 4_thresh3.png
│   ├── 4_thresh5.png
│   ├── 5_thresh3.png
│   ├── 5_thresh5.png
│   ├── 6_thresh3.png
│   ├── 7_thresh3.png
│   ├── 9_thresh3.png
│   ├── Block_diagram
│   ├── FSM
│   ├── total time taken.png
│   └── Verification
│
├── Sample Outputs/
│   ├── conv_output.csv
│   └── threshold_output.csv
│
├── TestBenches/
│   ├── tb_bcnn_conv3x3_top.v
│   ├── tb_Patch_extractor_28x28.v
│   ├── tb_systolic_chain_3x3.v
│   ├── tb_Systolic_PE.v
│   └── tb_threshold_activation.v
│
└── Visualisation.py
```

---

# Requirements

## Hardware Design Tools

- ModelSim / QuestaSim
- Cadence Genus
- Any Verilog Simulator

## Python Libraries

Install dependencies:

```bash
pip install numpy pandas matplotlib
```

---

# Running the Simulation

## 1. Compile Verilog Files


---

## 2. Start Simulation


---

# CSV Output Generation

The testbench automatically generates:

| File | Description |
|------|-------------|
| `conv_output.csv` | Raw convolution popcount outputs |
| `threshold_output.csv` | Binary thresholded outputs |

Generated using:

```verilog
$fopen()
$fwrite()
$fclose()
```

These files are stored in:

```text
Sample Outputs/
```

---

# Python Visualization

The generated CSV files can be visualized using:

```text
Visualisation.py
```

---

# Example Visualization Script

```python
import numpy as np
import matplotlib.pyplot as plt
import pandas as pd

def load_csv(path):
    data = pd.read_csv(path, header=None)
    return data.to_numpy()

conv = load_csv("conv_output.csv")
thresh = load_csv("threshold_output.csv")

plt.figure(figsize=(12, 8))

plt.subplot(2,1,1)
plt.imshow(conv, cmap='viridis', origin='lower')
plt.title("Convolution Output")
plt.colorbar()

plt.subplot(2,1,2)
plt.imshow(thresh, cmap='gray', origin='lower')
plt.title("Threshold Output")
plt.colorbar()

plt.tight_layout()
plt.show()
```

---

# Example Results

| Metric | Value |
|--------|-------|
| Operating Frequency | 200 MHz |
| Throughput | 3.04 GOPS |
| Power Consumption | 2.985 mW |
| Energy Efficiency | 1.02 TOPS/W |
| Latency | ~2 µs |
| Energy per Operation | ~0.98 pJ/op |
| FPS | ~500,000 |
| Cell Count | 2,551 |
| Clock Gates | 46 |

---

# Design Methodology

The architecture replaces conventional multiply–accumulate operations using:

\[
Y = \text{popcount}(X \text{ XNOR } W)
\]

where:
- \(X\) = binary input patch
- \(W\) = binary kernel weights

Advantages:
- Lower switching activity
- Reduced power consumption
- Smaller silicon area
- Faster computation

---

# Verification Strategy

Functional verification includes:

- Directed testbench validation
- Streaming image testing
- Threshold variation testing
- Pipeline synchronization checks
- CSV/Python cross-validation
- Waveform analysis using ModelSim

---

# ASIC Synthesis

Synthesized using:
- Cadence Genus
- CMOS Standard-Cell Library

Analysis Performed:
- Timing Closure
- Area Optimization
- Dynamic Power Estimation
- Throughput Analysis

Generated reports:
- `area_optimised.rpt`
- `power_optimised.rpt`
- `timing_optimised.rpt`

---

# Simulation Outputs

The repository includes:
- Convolution feature maps
- Thresholded binary outputs
- Timing analysis images
- Performance screenshots

Located in:

```text
Images/
```

---

# Future Improvements

- Multi-layer BCNN support
- Multi-channel convolution
- On-chip SRAM buffering
- AXI/SoC integration
- Mixed-precision support
- Full physical design flow
- Advanced technology node migration

---

# Applications

- Edge-AI systems
- Embedded vision
- IoT smart cameras
- Low-power inference accelerators
- Real-time image processing
- Always-on AI hardware

---

# Author

**Aryan Kodan**  
Electronics and Communication Engineering  
ASIC / VLSI / Edge-AI Research

---

# License

This project is intended for academic and research purposes.