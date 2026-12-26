# Used by GoatolaVideos

The package links no library.

`Sources/GoatolaVideos/YouTubeFetcher.swift` makes the same three requests as [youtube-transcript-plus](https://github.com/ericmmartin/youtube-transcript-plus) 2.0.5 and reads the answers the same way. That covers the page, the `ANDROID` player request, the pattern that finds each caption line and the browser name it sends. Its notice:

```
MIT License

Copyright (c) 2020 Sylvestre Bouchot (original youtube-transcript project)
Copyright (c) 2025 Eric Martin

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

Everything else, along with the test fixtures, comes from Jared's own [youtube-mcp](https://github.com/AlonzoJI/youtube-mcp).
