// Only the trusted verification backend may write this record.
export function hasCurrentMatchAge(record, now = Date.now()) {
  const expiresAt = record.get('adultVerificationExpiresAt');
  const expiry = typeof expiresAt?.toMillis === 'function' ? expiresAt.toMillis() : NaN;
  return record.get('adultVerified') === true && Number.isFinite(expiry) && expiry > now;
}
