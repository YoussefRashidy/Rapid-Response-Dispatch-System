import { useSyncExternalStore } from 'react';
import { createDuty } from './duty';
import { phone } from './phone';

export const duty = createDuty(phone);

export const useDuty = () => useSyncExternalStore(duty.subscribe, duty.state);
