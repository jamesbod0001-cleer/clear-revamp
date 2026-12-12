/// Outside a browser the phone's own contact picker is used (see phone_contacts.dart), so there is nothing here.
bool get browserContactPickerAvailable => false;

Future<({String name, String? number})?> pickBrowserContact() async => null;
