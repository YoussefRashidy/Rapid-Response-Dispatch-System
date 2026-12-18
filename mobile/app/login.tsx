import { useState, type ReactNode } from 'react';
import { KeyboardAvoidingView, Pressable, ScrollView, StyleSheet, TextInput, View, type TextInputProps } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ApiError, type NewAccount } from '@dispatch/shared';
import { EmergencyIcon } from '../src/EmergencyIcon';
import { allowLocalNetwork } from '../src/localNetwork';
import { parseServerAddress } from '../src/serverAddress';
import { useSession } from '../src/session';
import { Button, colors, Icon, IconButton, Message, Text, type IconName } from '../src/ui';

type Errors = Partial<Record<'fullName' | 'email' | 'password' | 'server' | 'form', string>>;

export default function Login() {
  const { api, notice, serverUrl, setServerUrl, signIn } = useSession();
  const [newAccount, setNewAccount] = useState(false);
  const [role, setRole] = useState<NewAccount['role']>('CITIZEN');
  const [fullName, setFullName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [visible, setVisible] = useState(false);
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Errors>(notice ? { form: notice } : {});

  function check(): Errors {
    const found: Errors = {};
    if (newAccount && !fullName.trim()) found.fullName = 'Enter your name';
    if (!/^\S+@\S+$/.test(email.trim())) found.email = 'Enter a valid email';
    if (!password) found.password = 'Enter your password';
    else if (newAccount && password.length < 8) found.password = 'Use at least 8 characters';
    if (!serverUrl) found.server = 'Enter the server address';
    return found;
  }

  async function submit() {
    const found = check();
    setErrors(found);
    if (Object.keys(found).length > 0) return;
    setBusy(true);
    try {
      if (!(await allowLocalNetwork())) {
        return setErrors({ form: 'The server is on your local network. Allow access to nearby devices in the app settings.' });
      }
      const session = newAccount
        ? await api.signUp({ fullName: fullName.trim(), email: email.trim(), password, role })
        : await api.login(email.trim(), password);
      if (session.role !== 'ADMIN') return signIn(session);
      setErrors({ form: 'Admins use the web dashboard, not this app.' });
    } catch (error) {
      if (!(error instanceof ApiError)) throw error;
      const { fullName, email, password } = error.fields;
      const known = fullName || email || password;
      if (known) setErrors({ fullName, email, password });
      else setErrors({ form: error.status === 0 ? `${error.message}. Check the address below.` : error.message });
    } finally {
      setBusy(false);
    }
  }

  function switchMode() {
    setNewAccount(!newAccount);
    setErrors({});
  }

  return (
    <SafeAreaView style={styles.screen}>
      <KeyboardAvoidingView behavior="padding" style={styles.screen}>
        <ScrollView contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
          <View style={styles.header}>
            <View style={styles.logo}><EmergencyIcon /></View>
            <Text type="headlineLarge">Rapid Response</Text>
            <Text color={colors.muted}>Citizen reporting & emergency dispatch</Text>
          </View>

          <View style={styles.card}>
            <View>
              <Text type="headline" accessibilityRole="header">{newAccount ? 'Create account' : 'Log in'}</Text>
              <Text color={colors.muted}>
                {newAccount ? 'Choose your role to get started.' : 'Enter your credentials to continue.'}
              </Text>
            </View>

            {newAccount && (
              <View style={styles.roles} accessibilityRole="radiogroup" accessibilityLabel="Account role">
                <RoleButton icon="person" label="Citizen" hint="Report incidents" selected={role === 'CITIZEN'} onPress={() => setRole('CITIZEN')} />
                <RoleButton icon="support-agent" label="Operator" hint="Respond to incidents" selected={role === 'OPERATOR'} onPress={() => setRole('OPERATOR')} />
              </View>
            )}
            {newAccount && (
              <Field label="Full name" icon="badge" error={errors.fullName} value={fullName} onChangeText={setFullName}
                placeholder="Your name" autoComplete="name" autoCapitalize="words" maxLength={120} />
            )}
            <Field label="Email" icon="mail" error={errors.email} value={email} onChangeText={setEmail}
              placeholder="you@example.com" keyboardType="email-address" autoComplete="email" autoCapitalize="none" autoCorrect={false} maxLength={255} />
            <Field label="Password" icon="lock" error={errors.password} value={password} onChangeText={setPassword}
              placeholder={newAccount ? 'At least 8 characters' : 'Enter your password'} secureTextEntry={!visible}
              autoComplete={newAccount ? 'new-password' : 'current-password'} autoCapitalize="none" autoCorrect={false} maxLength={72}
              onSubmitEditing={() => void submit()}>
              <IconButton icon={visible ? 'visibility-off' : 'visibility'} label={visible ? 'Hide password' : 'Show password'}
                color={colors.muted} onPress={() => setVisible(!visible)} style={styles.eye} />
            </Field>

            {errors.form && <Message kind="error">{errors.form}</Message>}
            <Button label={newAccount ? 'Create Account' : 'Log In'} busy={busy} onPress={() => void submit()} />

            <View style={styles.switch}>
              <Text color={colors.muted}>{newAccount ? 'Already have an account?' : "Don't have an account?"}</Text>
              <Pressable accessibilityRole="button" hitSlop={12} onPress={switchMode}>
                <Text type="label" color={colors.onBlue} style={styles.link}>{newAccount ? 'Log in' : 'Sign up'}</Text>
              </Pressable>
            </View>
          </View>

          <ServerAddress key={serverUrl} value={serverUrl} error={errors.server} onSave={setServerUrl} />
        </ScrollView>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}

/** The server runs on a computer in the local network, so its address can change from place to place. */
function ServerAddress({ value, error, onSave }: { value: string; error?: string; onSave(url: string): void }) {
  const [editing, setEditing] = useState(!value);
  const [text, setText] = useState(value);
  const [invalid, setInvalid] = useState(false);

  if (!editing) {
    return (
      <Pressable accessibilityRole="button" accessibilityLabel={`Change the server address, now ${value}`} hitSlop={8}
        onPress={() => setEditing(true)} style={styles.server}>
        <Icon name="dns" size={16} />
        <Text type="mono" color={colors.muted}>{value}</Text>
        <Text type="label" color={colors.onBlue} style={styles.link}>Change</Text>
      </Pressable>
    );
  }
  function save() {
    const url = parseServerAddress(text);
    setInvalid(!url);
    if (!url) return;
    setEditing(false);
    onSave(url);
  }
  return (
    <View style={styles.card}>
      <Field label="Server address" icon="dns" error={invalid ? 'Enter an address like 192.168.1.5:8080' : error} value={text} onChangeText={setText}
        placeholder="192.168.1.5:8080" keyboardType="url" autoCapitalize="none" autoCorrect={false} onSubmitEditing={save} />
      <Button label="Save address" onPress={save} />
    </View>
  );
}

interface RoleButtonProps {
  icon: IconName;
  label: string;
  hint: string;
  selected: boolean;
  onPress(): void;
}

function RoleButton({ icon, label, hint, selected, onPress }: RoleButtonProps) {
  const color = selected ? '#FFFFFF' : colors.navy;
  return (
    <Pressable accessibilityRole="radio" accessibilityState={{ checked: selected }} onPress={onPress}
      style={[styles.role, selected && styles.roleSelected]}>
      <Icon name={icon} size={22} color={color} />
      <Text type="button" color={color}>{label}</Text>
      <Text type="small" color={selected ? colors.border : colors.muted} style={styles.roleHint}>{hint}</Text>
    </Pressable>
  );
}

interface FieldProps extends TextInputProps {
  label: string;
  icon: IconName;
  error?: string;
  children?: ReactNode;
}

function Field({ label, icon, error, children, ...input }: FieldProps) {
  const [focused, setFocused] = useState(false);
  return (
    <View style={styles.field}>
      <Text type="label">{label}</Text>
      <View style={[styles.inputBox, focused && styles.inputFocused, error !== undefined && styles.inputError]}>
        <Icon name={icon} />
        <TextInput {...input} accessibilityLabel={label} placeholderTextColor={colors.muted} style={styles.input}
          onFocus={() => setFocused(true)} onBlur={() => setFocused(false)} />
        {children}
      </View>
      {error && <Text type="small" color={colors.onRed} accessibilityLiveRegion="polite">{error}</Text>}
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.surfaceLow },
  content: { flexGrow: 1, justifyContent: 'center', padding: 16, paddingVertical: 24, gap: 24 },
  header: { alignItems: 'center', gap: 4 },
  logo: { width: 64, height: 64, marginBottom: 4, borderRadius: 16, backgroundColor: colors.navy, alignItems: 'center', justifyContent: 'center' },
  card: { padding: 24, gap: 16, borderRadius: 20, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  roles: { flexDirection: 'row', gap: 8 },
  role: { flex: 1, minHeight: 84, padding: 8, gap: 4, borderRadius: 12, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surfaceLow, alignItems: 'center', justifyContent: 'center' },
  roleSelected: { backgroundColor: colors.navy, borderColor: colors.navy },
  roleHint: { textAlign: 'center' },
  field: { gap: 4 },
  inputBox: { minHeight: 48, paddingLeft: 12, flexDirection: 'row', alignItems: 'center', borderRadius: 12, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surfaceLow },
  inputFocused: { borderColor: colors.navy, backgroundColor: colors.surface },
  inputError: { borderColor: colors.emergency },
  input: { flex: 1, minHeight: 48, paddingHorizontal: 8, fontFamily: 'InstrumentSans_400Regular', fontSize: 14, color: colors.navy },
  eye: { backgroundColor: 'transparent' },
  switch: { flexDirection: 'row', flexWrap: 'wrap', justifyContent: 'center', alignItems: 'center', gap: 6, paddingTop: 12, borderTopWidth: 1, borderTopColor: colors.border },
  link: { textDecorationLine: 'underline' },
  server: { flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: 6, minHeight: 32 },
});
