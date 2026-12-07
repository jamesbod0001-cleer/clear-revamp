import { fail } from './auth.utils';

export function domesticTracking(input: any) {
  const provider = typeof input.carrier === 'string' ? input.carrier.trim() : '';
  if (!/^[\p{L}\p{N}][\p{L}\p{N} .&-]{1,49}$/u.test(provider)) {
    fail('INVALID_COURIER', 'Enter the courier name on the receipt.');
  }
  const number = typeof input.trackingNumber === 'string'
    ? input.trackingNumber.replace(/\s/g, '').toUpperCase() : '';
  if (!/^[A-Z0-9][A-Z0-9-]{3,39}$/.test(number)) {
    fail('INVALID_TRACKING_NUMBER', 'Enter the waybill number on the receipt.');
  }
  return { provider, waybillNumber: number, destinationCountry: 'NG', externalTracking: true };
}

export function internationalTracking(input: any) {
  const country = typeof input.destinationCountry === 'string' ? input.destinationCountry.trim().toUpperCase() : '';
  if (!/^[A-Z]{2}$/.test(country) || country === 'NG') {
    fail('INVALID_DESTINATION', 'Choose the country where the parcel is going.');
  }
  const number = typeof input.trackingNumber === 'string' ? input.trackingNumber.replace(/\s/g, '').toUpperCase() : '';
  if (!/^[A-Z0-9]{8,30}$/.test(number)) {
    fail('INVALID_TRACKING_NUMBER', 'Enter the tracking number on the courier receipt.');
  }
  const providers = {
    DHL: `https://www.dhl.com/global-en/home/tracking.html?tracking-id=${number}`,
    UPS: `https://www.ups.com/track?tracknum=${number}`,
    FedEx: `https://www.fedex.com/fedextrack/?trknbr=${number}`,
  };
  if (typeof input.carrier !== 'string' || !Object.hasOwn(providers, input.carrier)) {
    fail('INVALID_COURIER', 'Choose DHL, UPS or FedEx.');
  }
  const carrier = input.carrier as keyof typeof providers;
  return { provider: carrier, trackingUrl: providers[carrier], waybillNumber: number, destinationCountry: country, externalTracking: true };
}
