# Using RouteWatch without the cable

The app always works on its own: map, planning, tickets and wallet are on the phone.
Three things need something outside the phone. All can be had for free, and each needs an account in your own name.

## 1. The AI (about 2 minutes)

Without a key the app plans with its own rules, and only a phone on the cable reaches the AI on the computer.

1. Open https://aistudio.google.com/apikey and sign in with a Google account.
2. Press **Create API key** and copy it. Do not add billing: without a card the key can never cost anything.
3. Paste it into `online.json`, between the quotes after `"AI_KEY":`
4. Build the app again (command below).

The app uses Gemini 3.5 Flash-Lite, which Google lists as free of charge on the free tier. Google limits how many
questions a free key can ask per day (see https://aistudio.google.com/rate-limit). When that is used up, the app plans
with its rules until the next day. On the free tier Google may use the questions to improve its products.

The key is inside the APK, so somebody determined could take it out and use up the free questions. If that happens,
delete the key on the same page and make a new one. An app with real customers would keep the key on its server.

**DeepSeek instead of Gemini:** `online.json` already names it (`AI_URL` and `AI_MODEL`). Paste a DeepSeek key into
`"AI_KEY"` and build again. DeepSeek charges for each question, and the key is inside the APK: keep only a little money
on it, and delete the key after the viva. For Gemini, remove the `AI_URL` and `AI_MODEL` lines.

## 2. Bookings between phones (about 15 minutes)

One phone can book without a server. For a rider's phone and an operator's phone to see the same booking, both must reach
the booking server. With the cable that is the computer. Without it, a free host can run it:

1. Put this folder in a private GitHub repository.
2. Open https://render.com, sign up, and choose **New > Web Service**, then that repository.
   Render finds the `Dockerfile` by itself. Choose the **Free** plan.
3. Copy the address Render shows, for example `https://something.onrender.com`, into `online.json`:

       {
         "AI_KEY": "...",
         "SERVER_URL": "https://something.onrender.com"
       }
4. Build the app again and install it on both phones.

The free plan sleeps after 15 minutes without visitors, needs about a minute to wake up, and then starts with an empty
day. Open the app a few minutes before showing it to somebody.

## 3. Payments (about 5 minutes)

Payments go through Polar's sandbox, where no real money moves.

1. Open https://sandbox.polar.sh, sign in and make an organization.
2. In **Settings > Payments**, set the default payment currency to **PKR**.
3. Make two products:
   - **RouteWatch wallet**: one-time, *pay what you want*, from Rs 200 to Rs 10,000.
   - **RouteWatch Premium**: monthly, Rs 850 (about US$2.99).
4. In **Catalog > Checkout Links**, make a link for each and paste them into `polar.sandbox.json`:

       {
         "POLAR_WALLET": "https://sandbox-api.polar.sh/...",
         "POLAR_PREMIUM": "https://sandbox-api.polar.sh/..."
       }
5. Build the app again. Pay with the test card `4242 4242 4242 4242`, any future date and any code.

## Building the app

    flutter build apk --release --dart-define-from-file=polar.sandbox.json --dart-define-from-file=online.json
