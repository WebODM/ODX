import os
import tempfile
import unittest

import numpy as np
import rasterio
from rasterio.transform import from_origin

from modules import orthophoto


class TestOrthophoto(unittest.TestCase):
    def test_merge_keeps_band_names(self):
        names = ("Red", "Green", "NIR", None)
        with tempfile.TemporaryDirectory() as d:
            files = []
            for i in range(2):
                f = os.path.join(d, "%s.tif" % i)
                with rasterio.open(f, "w", driver="GTiff", width=64, height=64, count=4, dtype="uint16", crs="EPSG:32633",
                                   transform=from_origin(500000 + i * 32, 5000000, 1, 1)) as dst:
                    dst.write(np.full((4, 64, 64), 1000, dtype="uint16"))
                    dst.descriptions = names
                feathered = os.path.join(d, "%s_feathered.tif" % i)
                orthophoto.feather_raster(f, feathered, blend_distance=5)
                files.append([feathered, feathered])

            merged = os.path.join(d, "merged.tif")
            orthophoto.merge(files, merged)
            with rasterio.open(merged) as src:
                self.assertEqual(src.descriptions, names)


if __name__ == '__main__':
    unittest.main()
