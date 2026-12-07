/// Parcel sizes people can pick without scales: (code, weight in kg, [length, width, height] in cm).
/// Used by the seller's booking form and by a buyer estimating a parcel when sending funds.
const parcelSizes = <(String, double, List<double>)>[
  ('S', 1, [20, 15, 10]),
  ('M', 3.5, [35, 25, 20]),
  ('L', 8, [50, 40, 30]),
];
