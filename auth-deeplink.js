import { App } from '@capacitor/app';

async function handleAuthUrl(url) {
  if (!url || !url.startsWith('lynkx://auth-callback')) return;

  const code = new URL(url).searchParams.get('code');
  if (!code) {
    console.error('LYNKX auth callback: confirmation code missing');
    return;
  }

  const client = window.lynkxSupabase;
  if (!client) {
    console.error('LYNKX auth callback: Supabase client unavailable');
    return;
  }

  const { error } = await client.auth.exchangeCodeForSession(code);
  if (error) console.error('LYNKX confirmation:', error.message);
  else window.dispatchEvent(new Event('lynkx-auth-confirmed'));
}

App.addListener('appUrlOpen', ({ url }) => handleAuthUrl(url));
App.getLaunchUrl().then(result => handleAuthUrl(result?.url));
