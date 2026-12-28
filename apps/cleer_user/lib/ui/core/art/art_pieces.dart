import 'package:cleer/ui/core/art/art_sheet.dart';

// Made with the art: where each piece sits in its picture, and where it goes in the drawing.
// If a picture in assets/images/art_*.webp is replaced, replace this file with the one that came with it.
// dart format off

/// The pieces in assets/images/art_safe.webp.
abstract final class SafeArt {
  static const String asset = 'assets/images/art_safe.webp';
  static const List<ArtPiece> body = [
    ArtPiece(2, 2, 550, 594, 40.5, 37.9, 206.2, 222.8),
  ];
  static const List<ArtPiece> notes1 = [
    ArtPiece(466, 1760, 229, 88, 76.1, 183.4, 85.9, 33),
  ];
  static const List<ArtPiece> notes2 = [
    ArtPiece(2, 1760, 230, 94, 80.6, 165, 86.2, 35.2),
  ];
  static const List<ArtPiece> notes3 = [
    ArtPiece(234, 1760, 230, 89, 76.1, 147.4, 86.2, 33.4),
  ];
  static const List<ArtPiece> coin1 = [
    ArtPiece(644, 1535, 108, 110, 140.6, 177.4, 40.5, 41.2),
  ];
  static const List<ArtPiece> coin2 = [
    ArtPiece(754, 1535, 90, 100, 144.8, 141.4, 33.8, 37.5),
  ];
  static const List<ArtPiece> door = [
    ArtPiece(554, 2, 354, 385, 44.2, 88.5, 132.8, 144.4),
    ArtPiece(168, 1535, 186, 216, 43.9, 88.5, 127.1, 147.4),
    ArtPiece(2, 1535, 164, 223, 42.8, 88.9, 112.1, 152.2),
    ArtPiece(264, 1295, 134, 232, 36.4, 88.9, 91.1, 157.9),
    ArtPiece(66, 1295, 89, 237, 30, 88.9, 60.4, 161.6),
    ArtPiece(2, 1295, 62, 238, 17.2, 88.9, 42, 162.4),
    ArtPiece(157, 1295, 105, 235, -13.5, 88.5, 71.2, 160.5),
    ArtPiece(400, 1295, 136, 231, -35.2, 88.1, 93, 157.5),
    ArtPiece(538, 1295, 156, 227, -48, 87.8, 106.5, 154.5),
    ArtPiece(696, 1295, 167, 224, -55.1, 87.4, 114, 152.6),
  ];
  static const List<ArtPiece> wheel = [
    ArtPiece(320, 598, 295, 351, 51.7, 99, 110.6, 131.6),
    ArtPiece(2, 952, 317, 341, 47.6, 100.9, 118.9, 127.9),
    ArtPiece(657, 952, 330, 321, 45, 104.6, 123.8, 120.4),
    ArtPiece(321, 952, 334, 327, 44.2, 103.5, 125.2, 122.6),
    ArtPiece(617, 598, 330, 345, 45, 100.1, 123.8, 129.4),
    ArtPiece(2, 598, 316, 352, 47.6, 99, 118.5, 132),
  ];
  static const List<ArtPiece> padlock = [
    ArtPiece(356, 1535, 164, 150, 145.1, 219.4, 61.5, 56.2),
  ];
  static const List<ArtPiece> shackle = [
    ArtPiece(522, 1535, 120, 122, 153.4, 191.2, 45, 45.8),
  ];
  static const List<ArtPiece> sparkGold = [
    ArtPiece(697, 1760, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
  static const List<ArtPiece> sparkMint = [
    ArtPiece(786, 1760, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
  static const List<ArtPiece> sparkSky = [
    ArtPiece(875, 1760, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
}

/// The pieces in assets/images/art_parcel.webp.
abstract final class ParcelArt {
  static const String asset = 'assets/images/art_parcel.webp';
  static const List<ArtPiece> back = [
    ArtPiece(343, 545, 495, 399, 54.4, 132, 185.6, 149.6),
    ArtPiece(2, 1890, 272, 224, 54.4, 129, 185.6, 152.6),
    ArtPiece(896, 1623, 272, 249, 54.4, 112.1, 185.6, 169.5),
    ArtPiece(847, 1318, 273, 272, 54.4, 96, 186, 185.6),
    ArtPiece(572, 1318, 273, 290, 54.4, 83.6, 186, 198),
    ArtPiece(297, 1318, 273, 301, 54.4, 76.5, 186.4, 205.1),
    ArtPiece(2, 1318, 293, 303, 48, 75, 199.9, 206.6),
    ArtPiece(2, 2, 611, 541, 24.7, 78.8, 229.1, 202.9),
    ArtPiece(615, 2, 635, 531, 18.4, 82.5, 238.1, 199.1),
  ];
  static const List<ArtPiece> front = [
    ArtPiece(840, 545, 503, 368, 52.9, 144.8, 188.6, 138),
    ArtPiece(1170, 1623, 277, 235, 52.9, 122.3, 188.6, 160.5),
    ArtPiece(617, 1623, 277, 259, 52.9, 106.1, 188.6, 176.6),
    ArtPiece(1122, 1318, 277, 265, 52.9, 102, 188.6, 180.8),
    ArtPiece(327, 1623, 288, 260, 45.4, 105.8, 196.1, 177),
    ArtPiece(2, 1623, 323, 265, 36, 102.4, 220.1, 180.4),
    ArtPiece(276, 1890, 372, 218, 31.1, 134.2, 253.5, 148.5),
    ArtPiece(2, 958, 670, 358, 31.9, 148.5, 251.2, 134.2),
    ArtPiece(674, 958, 643, 358, 33.8, 148.5, 241.1, 134.2),
  ];
  static const List<ArtPiece> shield = [
    ArtPiece(2, 545, 339, 411, 89.6, 34.9, 127.1, 154.1),
  ];
  static const List<ArtPiece> tick = [
    ArtPiece(415, 2116, 54, 57, 108.8, 105.8, 20.2, 21.4),
    ArtPiece(348, 2116, 65, 77, 108.8, 105.8, 24.4, 28.9),
    ArtPiece(2, 2116, 77, 95, 108.8, 105.8, 28.9, 35.6),
    ArtPiece(1024, 1890, 90, 113, 108.8, 105.8, 33.8, 42.4),
    ArtPiece(1116, 1890, 116, 113, 108.8, 105.8, 43.5, 42.4),
    ArtPiece(1234, 1890, 143, 113, 108.8, 105.8, 53.6, 42.4),
    ArtPiece(851, 1890, 171, 136, 108.8, 97.1, 64.1, 51),
    ArtPiece(650, 1890, 199, 161, 108.8, 87.8, 74.6, 60.4),
  ];
  static const List<ArtPiece> sparkGold = [
    ArtPiece(81, 2116, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
  static const List<ArtPiece> sparkMint = [
    ArtPiece(170, 2116, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
  static const List<ArtPiece> sparkSky = [
    ArtPiece(259, 2116, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
}

/// The pieces in assets/images/art_handshake.webp.
abstract final class HandshakeArt {
  static const String asset = 'assets/images/art_handshake.webp';
  static const List<ArtPiece> leftHand = [
    ArtPiece(2, 2, 670, 367, -25.1, 119.2, 251.2, 137.6),
  ];
  static const List<ArtPiece> rightHand = [
    ArtPiece(2, 371, 598, 349, 102.4, 130.9, 224.2, 130.9),
  ];
  static const List<ArtPiece> rightGrip = [
    ArtPiece(2, 722, 250, 288, 102.4, 130.9, 93.8, 108),
  ];
  static const List<ArtPiece> coin = [
    ArtPiece(468, 722, 145, 146, 64.1, 58.1, 54.4, 54.8),
  ];
  static const List<ArtPiece> parcel = [
    ArtPiece(254, 722, 212, 179, 169.9, 54, 79.5, 67.1),
  ];
  static const List<ArtPiece> sparkGold = [
    ArtPiece(2, 1012, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
  static const List<ArtPiece> sparkMint = [
    ArtPiece(91, 1012, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
  static const List<ArtPiece> sparkSky = [
    ArtPiece(180, 1012, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
}

/// The pieces in assets/images/art_delivery.webp.
abstract final class DeliveryArt {
  static const String asset = 'assets/images/art_delivery.webp';
  static const List<ArtPiece> shop = [
    ArtPiece(612, 666, 369, 296, -63.8, -82.5, 123, 98.7),
  ];
  static const List<ArtPiece> house = [
    ArtPiece(2, 973, 420, 276, -61.2, -77.9, 140, 92),
  ];
  static const List<ArtPiece> bike = [
    ArtPiece(781, 334, 303, 305, -47.8, -93.3, 101, 101.7),
    ArtPiece(1086, 334, 303, 305, -47.8, -93.3, 101, 101.7),
    ArtPiece(2, 666, 303, 305, -47.8, -93.3, 101, 101.7),
    ArtPiece(307, 666, 303, 305, -47.8, -93.3, 101, 101.7),
  ];
  static const List<ArtPiece> van = [
    ArtPiece(505, 973, 375, 256, -59.5, -72.7, 125, 85.3),
    ArtPiece(882, 973, 375, 256, -59.5, -72.7, 125, 85.3),
    ArtPiece(2, 1251, 375, 256, -59.5, -72.7, 125, 85.3),
    ArtPiece(379, 1251, 375, 256, -59.5, -72.7, 125, 85.3),
  ];
  static const List<ArtPiece> bus = [
    ArtPiece(2, 2, 458, 330, -74.3, -91.6, 152.7, 110),
    ArtPiece(462, 2, 458, 330, -74.3, -91.6, 152.7, 110),
    ArtPiece(922, 2, 458, 330, -74.3, -91.6, 152.7, 110),
    ArtPiece(2, 334, 458, 330, -74.3, -91.6, 152.7, 110),
  ];
  static const List<ArtPiece> parcel = [
    ArtPiece(2, 1509, 217, 135, -29.7, -36.3, 72.3, 45),
    ArtPiece(982, 1509, 130, 90, -29.7, -41.3, 72.3, 50),
    ArtPiece(850, 1509, 130, 100, -29.7, -47, 72.3, 55.7),
    ArtPiece(718, 1509, 130, 105, -29.7, -49.7, 72.3, 58.3),
    ArtPiece(445, 1509, 133, 110, -31, -52.3, 73.7, 61),
    ArtPiece(580, 1509, 136, 110, -32.7, -52.7, 75.3, 61.3),
    ArtPiece(756, 1251, 235, 180, -35.7, -51.3, 78.3, 60),
    ArtPiece(993, 1251, 239, 177, -37, -50.3, 79.7, 59),
  ];
  static const List<ArtPiece> door = [
    ArtPiece(462, 334, 317, 327, -56.3, -99.8, 105.7, 109),
  ];
  static const List<ArtPiece> people = [
    ArtPiece(983, 666, 303, 286, -47.3, -84.4, 101, 95.3),
  ];
  static const List<ArtPiece> tick = [
    ArtPiece(318, 1509, 125, 129, -20.8, -21.5, 41.7, 43),
  ];
  static const List<ArtPiece> lock = [
    ArtPiece(221, 1509, 95, 133, -15.8, -30.2, 31.7, 44.3),
  ];
  static const List<ArtPiece> tree = [
    ArtPiece(1234, 1251, 163, 156, -23, -45.4, 54.3, 52),
  ];
  static const List<ArtPiece> cloud = [
    ArtPiece(2, 1646, 147, 83, -23.8, -16.8, 49, 27.7),
  ];
  static const List<ArtPiece> busStop = [
    ArtPiece(424, 973, 79, 259, -13.3, -83.7, 26.3, 86.3),
  ];
  static const List<ArtPiece> sparkGold = [
    ArtPiece(1114, 1509, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
  static const List<ArtPiece> sparkMint = [
    ArtPiece(1203, 1509, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
  static const List<ArtPiece> sparkSky = [
    ArtPiece(1292, 1509, 87, 88, 126.8, 126.4, 46.5, 47.2),
  ];
}
