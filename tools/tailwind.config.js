// Tailwind config for SprintShift. Run tools/build-css.sh after adding new utility classes.
module.exports = {
  content: {
    files: ['./sprintshift.html'],
    // Don't scan the previously generated CSS block, only the markup and scripts
    transform: { html: (src) => src.replace(/\/\* tailwind:start[\s\S]*?tailwind:end \*\//, '') }
  },
  theme: {
    extend: {
      fontFamily: {
        sans: ['Inter', 'system-ui', '-apple-system', 'Segoe UI', 'Roboto', 'sans-serif'],
        mono: ['ui-monospace', 'SFMono-Regular', 'Menlo', 'Monaco', 'Consolas', 'monospace']
      }
    }
  }
};
