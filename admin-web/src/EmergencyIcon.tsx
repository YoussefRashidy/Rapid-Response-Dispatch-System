/** The six-armed emergency star of the logo. */
export function EmergencyIcon() {
  return (
    <svg viewBox="0 0 24 24" width="22" height="22" fill="#EF4444" aria-hidden="true">
      {[0, 60, 120].map((angle) => (
        <rect key={angle} x="9.5" y="2" width="5" height="20" rx="1" transform={`rotate(${angle} 12 12)`} />
      ))}
    </svg>
  );
}
