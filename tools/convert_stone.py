"""Extract data from KifuCam Assets/nn_bew.mlmodel (MIT), with coremltools 8.3 protobuf and numpy."""
from pathlib import Path
import sys
import hashlib
import numpy as np
from coremltools.proto import Model_pb2

raw = Path(sys.argv[1]).read_bytes()
assert hashlib.sha256(raw).hexdigest() == 'c9b9a6c3f5b37af2c85067cd03999ceed206e9577a93175b41d7c382f6f1c412'
net = Model_pb2.Model.FromString(raw).neuralNetworkClassifier
assert list(net.stringClassLabels.vector) == ['b','e','w']
with open('entry/src/main/resources/rawfile/stone.bin', 'wb') as out:
    def data(x):
        return np.array(x.floatValue, dtype='<f4')
    for layer in net.layers:
        if layer.HasField('convolution'):
            conv = layer.convolution
            data(conv.weights).reshape(conv.outputChannels,conv.kernelChannels,*conv.kernelSize).transpose(2,3,1,0).tofile(out)
            data(conv.bias).tofile(out)
        elif layer.HasField('batchnorm'):
            bn = layer.batchnorm
            scale = data(bn.gamma) / np.sqrt(data(bn.variance)+bn.epsilon)
            scale.tofile(out)
            (data(bn.beta)-data(bn.mean)*scale).tofile(out)
