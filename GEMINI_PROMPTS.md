# Gemini prompts: only the new pictures

These are for the vans and the online booking. The sign-in picture and animation, the mascot, the
"no trip yet" picture, the app icon and the first slide photos already exist, so there is nothing
to do for them.

Save each result under the name in its heading, in the folder shown. They are for the slides and
the video. The app works without them.

The vans are described as "a small high-roof passenger van" and not by brand, so that no maker's
logo appears.

# Photos for the slides

**Send this first, then 1 to 3 in the same chat**

```text
I am making a 16:9 business-style presentation about RouteWatch, a live bus and van app for Islamabad and Rawalpindi. Keep every picture in one style: realistic photography, clean and modern, soft daylight, colours limited to warm yellow (#FBB900), near black, white and light grey. No text, no letters, no numbers, no logos, no watermarks, no readable number plates. Do not make the pictures yet; reply "ready".
```

## 1. Local vans: `art/slides/van.jpg`

```text
Landscape 4:3. A small white high-roof passenger van with a yellow stripe standing at the side of a busy road in Rawalpindi, its sliding door open. The conductor stands by the door and people are getting in. Natural and candid, nobody looks at the camera.
```

## 2. Booking a seat: `art/slides/booking.jpg`

```text
Landscape 4:3. A close-up of a student's hands holding a black smartphone with a completely plain white screen, facing the camera straight on. Behind it, softly blurred, a small white high-roof passenger van is arriving.
```

## 3. The crew sees it: `art/slides/crew.jpg`

```text
Landscape 4:3. Inside a small passenger van: the conductor, seen from behind the shoulder, holds a smartphone with a completely plain white screen and looks at two empty seats. The driver sits in front. Soft daylight through the windows.
```

# Vectors

Gemini answers with code. Paste it into a text file and save it under the name shown.

## 4. Van from the side: `art/van_side.svg`

```text
Write clean SVG code (viewBox 0 0 400 220, no external files, no text elements, no logo) for a side view of a small high-roof passenger van facing right. White body with one warm yellow (#FBB900) stripe along the side, near black (#111111) windows: one windscreen, one front door window, three passenger windows. A sliding door line, two wheels with light grey hubs, a small headlight. Flat shapes, rounded corners, thin #111111 outline. Reply with the code only.
```

## 5. How online booking works: `art/online_booking.svg`

```text
Write clean SVG code (viewBox 0 0 1200 420, no external files, no text elements) for a simple diagram. Left: a phone outline with a seat icon on its screen. Middle: a rounded square server with three small lights. Right: two phone outlines, one with a steering wheel icon and one with a list and a tick. A solid yellow (#FBB900) arrow goes from the left phone to the server, and two yellow arrows go from the server to the right phones. Everything else in near black (#111111) lines on a white background, flat, equal line width of 6. Leave 60 units free under each object for a label I will add myself. Reply with the code only.
```

# Animation

## 6. A seat is booked: `video/booking.mp4`

```text
A 6 second flat vector animation, 16:9, white background. A phone on the left shows a simple grid of 14 small seats. One seat turns warm yellow (#FBB900). A yellow dot travels along a line to a second phone on the right, where the same seat turns yellow and a small tick appears. Smooth and simple, only yellow, near black, white and light grey. No text, no letters, no numbers, no logos.
```

# Check before you use them

- Zoom in and look for stray letters, logos, or hands and wheels that look wrong.
- For the vectors, open the `.svg` file in a browser first.
- Say in your report that the art was made with Gemini if your university asks you to declare AI use.
