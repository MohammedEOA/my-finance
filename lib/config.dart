/// Supabase project used for sign-in and sync. Both values are public by
/// design (they ship inside the app); row-level security on the server is
/// what keeps each person's data private.
const supabaseUrl = 'https://zoabfatbxxvvsgexhxvi.supabase.co';
const supabaseAnonKey = 'sb_publishable_1KA3OfoVlWwGuJokO29OlQ_5jgHoN-1';

bool get cloudConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

/// Firebase project used only to deliver instant notifications (family requests,
/// apologies). Public values from google-services.json; empty = not set up yet,
/// and the app keeps checking for news when it is opened.
const fcmApiKey = '';
const fcmAppId = '';
const fcmSenderId = '';
const fcmProjectId = '';

bool get pushConfigured => fcmApiKey.isNotEmpty && fcmAppId.isNotEmpty && fcmSenderId.isNotEmpty;
