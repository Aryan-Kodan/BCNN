import numpy as np
import matplotlib.pyplot as plt
import pandas as pd

def load_csv(path):
    data = pd.read_csv(path, header=None)
    return data.to_numpy()

conv1 = load_csv("layer1_conv_output.csv")
pool1 = load_csv("layer1_pooled_output.csv")
conv2 = load_csv("layer2_conv_output.csv")
pool2 = load_csv("layer2_pooled_output.csv")

plt.figure(figsize=(12, 8))

# Layer 1 Convolution
plt.subplot(2, 2, 1)
plt.imshow(conv1, cmap='viridis')
plt.title("Layer 1 Convolution Output")
plt.colorbar(fraction=0.046, pad=0.04)
plt.gca().invert_xaxis()
plt.gca().invert_yaxis()

# Layer 1 Pooling
plt.subplot(2, 2, 2)
plt.imshow(pool1, cmap='viridis')
plt.title("Layer 1 Pooled Output")
plt.colorbar(fraction=0.046, pad=0.04)
plt.gca().invert_xaxis()
plt.gca().invert_yaxis()

# Layer 2 Convolution
plt.subplot(2, 2, 3)
plt.imshow(conv2, cmap='viridis')
plt.title("Layer 2 Convolution Output")
plt.colorbar(fraction=0.046, pad=0.04)
plt.gca().invert_xaxis()
plt.gca().invert_yaxis()

# Layer 2 Pooling
plt.subplot(2, 2, 4)
plt.imshow(pool2, cmap='viridis')
plt.title("Layer 2 Pooled Output")
plt.colorbar(fraction=0.046, pad=0.04)
plt.gca().invert_xaxis()
plt.gca().invert_yaxis()

plt.tight_layout()
plt.show()
