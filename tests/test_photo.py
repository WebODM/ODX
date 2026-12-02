import unittest
import os
import shutil

from modules.photo import ODM_Photo


class TestPhoto(unittest.TestCase):
    def setUp(self):
        pass

    def test_jpeg_xl(self):
        photo = ODM_Photo("tests/assets/test_0001.jxl")
        self.assertEqual(photo.width, 1280)
        self.assertEqual(photo.height, 1024)
        self.assertEqual(photo.camera_make, "Lab 308")
        self.assertEqual(photo.camera_model, "Smart Pilot Cam")
        self.assertEqual(photo.orientation, 1)
        self.assertEqual(photo.utc_time, 1755297953000.0)
        self.assertEqual(photo.latitude, 44.058116008051655)
        self.assertEqual(photo.longitude, -121.31559406946837)
        self.assertEqual(photo.altitude, 2019.845)
        self.assertEqual(photo.yaw, 105.780071)
        self.assertEqual(photo.pitch, 40)
        self.assertEqual(photo.roll, 0)

    def test_skydio_orientation(self):
        # Skydio X10: the camera attitude as drone-skydio:CameraOrientationNED child elements
        photo = ODM_Photo("tests/assets/skydio_x10.jpg")
        self.assertEqual(photo.camera_make, "Skydio")
        self.assertEqual((photo.yaw, photo.pitch, photo.roll), (304.465432, -88.91552, -62.799193))
        self.assertTrue(photo.pitch_offset)
        self.assertAlmostEqual(photo.pitch_from_nadir(), 1.08448, places=5)

        # The same attitude as Camera:Yaw/Pitch/Roll (image top heading, pitch 0 = nadir)
        # gives the same omega/phi/kappa
        self.assertTrue(photo.has_opk())
        from opensfm.geo import opk_from_ypr
        expected = opk_from_ypr(photo.latitude, photo.longitude, photo.altitude, 241.662, 0.496, -0.965)
        for k in ["omega", "phi", "kappa"]:
            self.assertAlmostEqual(getattr(photo, k), expected[k], places=2)

    def test_skydio_orientation_attributes(self):
        # Other firmware writes Roll/Pitch/Yaw as attributes
        photo = ODM_Photo("tests/assets/skydio_x10.jpg")
        photo.set_ypr_from_xmp({'drone-skydio:CameraOrientationNED': {
            '@drone-skydio:Roll': '-62.40', '@drone-skydio:Pitch': '-88.92', '@drone-skydio:Yaw': '304.42'}})
        self.assertEqual((photo.yaw, photo.pitch, photo.roll), (304.42, -88.92, -62.40))
        self.assertTrue(photo.pitch_offset)

        # Camera:Yaw/Pitch/Roll, when present, still take precedence
        photo.set_ypr_from_xmp({'@Camera:Yaw': '241.66', '@Camera:Pitch': '0.5', '@Camera:Roll': '-0.96',
            'drone-skydio:CameraOrientationNED': {'@drone-skydio:Roll': '-62.40', '@drone-skydio:Pitch': '-88.92', '@drone-skydio:Yaw': '304.42'}})
        self.assertEqual((photo.yaw, photo.pitch, photo.roll), (241.66, 0.5, -0.96))
        self.assertFalse(photo.pitch_offset)

if __name__ == '__main__':
    unittest.main()