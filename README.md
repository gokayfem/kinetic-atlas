# Kinetic Atlas

[Open the interactive course](https://gokayfem.github.io/kinetic-atlas/) · [Download all 50 GLSL files](https://gokayfem.github.io/kinetic-atlas/downloads/kinetic-atlas-glsl.zip) · [Watch the ten-minute film](https://v3b.fal.media/files/b/0ab4eba4/LrdlvghlEGEEphPuK5e4i_Kinetic%20Atlas%20-%20full%20physics%20course.mp4) · [Read the lesson guide](https://gokayfem.github.io/kinetic-atlas/guide/lesson-guide.pdf)

Fifty interactive physics experiments drawn with procedural fragment shaders. Change a physical parameter, scrub time, orbit the apparatus, and compare your prediction with the equation. Each lesson also has a narrated 12-second demonstration.

## Run or edit a shader

Each file in [shaders/](shaders/) is a complete GLSL ES 3.00 fragment shader with a native `main()`. The site fetches these same files. All geometry, light and materials are computed in the shader. Four uniforms drive each experiment.

| Uniform | Type | Meaning |
| --- | --- | --- |
| `uResolution` | `vec2` | Framebuffer width and height in pixels |
| `uTime` | `float` | Elapsed simulation time in seconds |
| `uParam` | `float` | Physical control, with its units, range and default at the top of each file |
| `uYaw` | `float` | Camera yaw offset in radians, initially zero |

To run locally, serve this directory with `python3 -m http.server 8000` and open `http://localhost:8000` in a WebGL 2 browser. Edit the corresponding shader and refresh the page. To refresh the downloadable archive, run `python3 tools/package_shaders.py`.

## Experiments

### Motion

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [01 · Uniform motion](https://gokayfem.github.io/kinetic-atlas/#study-01) | [GLSL](shaders/01-uniform-motion.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8d/Nvjx9bC7WMAb29kFWJHxb_01-uniform-motion.mp4) |
| [02 · Constant acceleration](https://gokayfem.github.io/kinetic-atlas/#study-02) | [GLSL](shaders/02-constant-acceleration.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8d/7KGNcKxPfJWjIarRE1rFd_02-constant-acceleration.mp4) |
| [03 · Free fall](https://gokayfem.github.io/kinetic-atlas/#study-03) | [GLSL](shaders/03-free-fall.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8d/qXTsWQOpa_LMUDgVQrM6a_03-free-fall.mp4) |
| [04 · Parabolic flight](https://gokayfem.github.io/kinetic-atlas/#study-04) | [GLSL](shaders/04-parabolic-flight.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8d/GvqIgWfF_Uq2abbeDYiOw_04-parabolic-flight.mp4) |
| [05 · Circular motion](https://gokayfem.github.io/kinetic-atlas/#study-05) | [GLSL](shaders/05-circular-motion.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8d/GUN5qmSQrph4ym02YhGXs_05-circular-motion.mp4) |

### Forces

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [06 · Inertia](https://gokayfem.github.io/kinetic-atlas/#study-06) | [GLSL](shaders/06-inertia.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8d/hwDao_F4ha0LNPsLZTm8Y_06-inertia.mp4) |
| [07 · Newton’s second law](https://gokayfem.github.io/kinetic-atlas/#study-07) | [GLSL](shaders/07-newtons-second-law.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8d/K-ChUqvTCbjwma9ykiCk4_07-newtons-second-law.mp4) |
| [08 · Friction on an incline](https://gokayfem.github.io/kinetic-atlas/#study-08) | [GLSL](shaders/08-friction-on-an-incline.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8e/ZqzaDFyMIhWWAjnKqVoKz_08-friction-on-an-incline.mp4) |
| [09 · Hooke’s law](https://gokayfem.github.io/kinetic-atlas/#study-09) | [GLSL](shaders/09-hookes-law.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8e/4egLyHxuQlDihpalNMW4W_09-hookes-law.mp4) |
| [10 · Terminal velocity](https://gokayfem.github.io/kinetic-atlas/#study-10) | [GLSL](shaders/10-terminal-velocity.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8e/fq1yQ9-zgbhAFMvUbepGv_10-terminal-velocity.mp4) |

### Energy and collisions

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [11 · Work and kinetic energy](https://gokayfem.github.io/kinetic-atlas/#study-11) | [GLSL](shaders/11-work-and-kinetic-energy.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8e/9vXa3WAk_avsRqNcrbCAB_11-work-and-kinetic-energy.mp4) |
| [12 · Gravitational energy](https://gokayfem.github.io/kinetic-atlas/#study-12) | [GLSL](shaders/12-gravitational-energy.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8e/UGMioxZOyd9Xig-tWtlzG_12-gravitational-energy.mp4) |
| [13 · Elastic collision](https://gokayfem.github.io/kinetic-atlas/#study-13) | [GLSL](shaders/13-elastic-collision.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8e/e3rWU-XZiu-wWMc2_ZqcB_13-elastic-collision.mp4) |
| [14 · Inelastic collision](https://gokayfem.github.io/kinetic-atlas/#study-14) | [GLSL](shaders/14-inelastic-collision.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8f/TgQxIuITzo9UNQ66RhQp2_14-inelastic-collision.mp4) |
| [15 · Restitution](https://gokayfem.github.io/kinetic-atlas/#study-15) | [GLSL](shaders/15-restitution.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb8f/nTtui0v6OXM0-JA2F4SSD_15-restitution.mp4) |

### Rotation and gravity

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [16 · Lever torque](https://gokayfem.github.io/kinetic-atlas/#study-16) | [GLSL](shaders/16-lever-torque.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9d/nI8k05Opw6BpxFDVAtPaV_16-lever-torque.mp4) |
| [17 · Moment of inertia](https://gokayfem.github.io/kinetic-atlas/#study-17) | [GLSL](shaders/17-moment-of-inertia.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9d/L-ZYVjve-z8Eh3YRPRApO_17-moment-of-inertia.mp4) |
| [18 · Angular momentum](https://gokayfem.github.io/kinetic-atlas/#study-18) | [GLSL](shaders/18-angular-momentum.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9d/Ggs0GxVJIswTD78-eN8d-_18-angular-momentum.mp4) |
| [19 · Kepler’s ellipse](https://gokayfem.github.io/kinetic-atlas/#study-19) | [GLSL](shaders/19-keplers-ellipse.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9d/ye1qPMGZvEaWoNyHFpqmR_19-keplers-ellipse.mp4) |
| [20 · Binary barycenter](https://gokayfem.github.io/kinetic-atlas/#study-20) | [GLSL](shaders/20-binary-barycenter.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9d/TFencwnCY6nVJ-aW8DEpp_20-binary-barycenter.mp4) |

### Oscillations

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [21 · Simple pendulum](https://gokayfem.github.io/kinetic-atlas/#study-21) | [GLSL](shaders/21-simple-pendulum.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9e/BmAQn_Y-DeuqoGv-g4E90_21-simple-pendulum.mp4) |
| [22 · Mass–spring oscillator](https://gokayfem.github.io/kinetic-atlas/#study-22) | [GLSL](shaders/22-mass-spring-oscillator.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9e/QkQ7LZvG1l4TFuN75MRwd_22-mass-spring-oscillator.mp4) |
| [23 · Damped oscillator](https://gokayfem.github.io/kinetic-atlas/#study-23) | [GLSL](shaders/23-damped-oscillator.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9e/AVEaRpUqwJfqwqxLj86F9_23-damped-oscillator.mp4) |
| [24 · Driven resonance](https://gokayfem.github.io/kinetic-atlas/#study-24) | [GLSL](shaders/24-driven-resonance.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9e/4KOXjf9siWRfVpuhIz7qT_24-driven-resonance.mp4) |
| [25 · Coupled oscillators](https://gokayfem.github.io/kinetic-atlas/#study-25) | [GLSL](shaders/25-coupled-oscillators.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9e/bFy2m-6gHBb16QI3D3WqZ_25-coupled-oscillators.mp4) |

### Waves and sound

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [26 · Traveling wave](https://gokayfem.github.io/kinetic-atlas/#study-26) | [GLSL](shaders/26-traveling-wave.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9e/dgtleb_x_GOsIMlJcpXmG_26-traveling-wave.mp4) |
| [27 · Standing waves](https://gokayfem.github.io/kinetic-atlas/#study-27) | [GLSL](shaders/27-standing-waves.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9e/mLU_3TAsWDP3bx_i8iJkQ_27-standing-waves.mp4) |
| [28 · Two-source interference](https://gokayfem.github.io/kinetic-atlas/#study-28) | [GLSL](shaders/28-two-source-interference.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9e/L3qD0d8Ezv7u_q0OWkbNb_28-two-source-interference.mp4) |
| [29 · Acoustic beats](https://gokayfem.github.io/kinetic-atlas/#study-29) | [GLSL](shaders/29-acoustic-beats.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9f/DgVlJWcli32QEkL1Qmlso_29-acoustic-beats.mp4) |
| [30 · Doppler effect](https://gokayfem.github.io/kinetic-atlas/#study-30) | [GLSL](shaders/30-doppler-effect.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9f/eTUI2Oapc6NydasTFQ2vV_30-doppler-effect.mp4) |

### Fluids and heat

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [31 · Hydrostatic pressure](https://gokayfem.github.io/kinetic-atlas/#study-31) | [GLSL](shaders/31-hydrostatic-pressure.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9f/zEM76AyVn0FpoVAC5ipCx_31-hydrostatic-pressure.mp4) |
| [32 · Buoyancy](https://gokayfem.github.io/kinetic-atlas/#study-32) | [GLSL](shaders/32-buoyancy.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eb9f/MfS2EA5bwFcvzx73IeqZN_32-buoyancy.mp4) |
| [33 · Flow through a constriction](https://gokayfem.github.io/kinetic-atlas/#study-33) | [GLSL](shaders/33-flow-through-a-constriction.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba0/udKFxWUk-1vT34scjKyn-_33-flow-through-a-constriction.mp4) |
| [34 · Heat diffusion](https://gokayfem.github.io/kinetic-atlas/#study-34) | [GLSL](shaders/34-heat-diffusion.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba0/mTDrum8uwo4NyVXJm7n24_34-heat-diffusion.mp4) |
| [35 · Temperature and molecular speed](https://gokayfem.github.io/kinetic-atlas/#study-35) | [GLSL](shaders/35-temperature-and-molecular-speed.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba0/NwuH-koSQ8yaX45A-JM0P_35-temperature-and-molecular-speed.mp4) |

### Fields and circuits

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [36 · Coulomb force](https://gokayfem.github.io/kinetic-atlas/#study-36) | [GLSL](shaders/36-coulomb-force.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba0/DscYBPf6QkXi9jnOSywYR_36-coulomb-force.mp4) |
| [37 · Electric dipole](https://gokayfem.github.io/kinetic-atlas/#study-37) | [GLSL](shaders/37-electric-dipole.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba0/mO1v0X5ujOcpMNMpI-Q1J_37-electric-dipole.mp4) |
| [38 · Parallel-plate capacitor](https://gokayfem.github.io/kinetic-atlas/#study-38) | [GLSL](shaders/38-parallel-plate-capacitor.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba1/dxxipmdAabLz60caiSG8j_38-parallel-plate-capacitor.mp4) |
| [39 · RC charging](https://gokayfem.github.io/kinetic-atlas/#study-39) | [GLSL](shaders/39-rc-charging.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba1/SMGllBJM8DJIyxy5kfWEj_39-rc-charging.mp4) |
| [40 · Magnetic circular motion](https://gokayfem.github.io/kinetic-atlas/#study-40) | [GLSL](shaders/40-magnetic-circular-motion.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba1/VdtgCxljiYjyBnPDwu0gn_40-magnetic-circular-motion.mp4) |

### Light

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [41 · Law of reflection](https://gokayfem.github.io/kinetic-atlas/#study-41) | [GLSL](shaders/41-law-of-reflection.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba1/WXg0yEyibjvJoOUTt90qF_41-law-of-reflection.mp4) |
| [42 · Snell’s law](https://gokayfem.github.io/kinetic-atlas/#study-42) | [GLSL](shaders/42-snells-law.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba1/FyPI-7zq-Tw8kWKIAx5VK_42-snells-law.mp4) |
| [43 · Total internal reflection](https://gokayfem.github.io/kinetic-atlas/#study-43) | [GLSL](shaders/43-total-internal-reflection.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba1/vDM8M1-Qtmvwwtv7eQPZM_43-total-internal-reflection.mp4) |
| [44 · Thin lens](https://gokayfem.github.io/kinetic-atlas/#study-44) | [GLSL](shaders/44-thin-lens.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba2/Jj8kXQVoNBh4qrIyfQECE_44-thin-lens.mp4) |
| [45 · Double-slit interference](https://gokayfem.github.io/kinetic-atlas/#study-45) | [GLSL](shaders/45-double-slit-interference.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba2/9kFUf5OnlNTZvsbVL6HJ5_45-double-slit-interference.mp4) |

### Modern physics

| Experiment | Source | Narrated clip |
| --- | --- | --- |
| [46 · Blackbody spectrum](https://gokayfem.github.io/kinetic-atlas/#study-46) | [GLSL](shaders/46-blackbody-spectrum.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba2/OC11NyzTx28H606dlWfYL_46-blackbody-spectrum.mp4) |
| [47 · Photoelectric threshold](https://gokayfem.github.io/kinetic-atlas/#study-47) | [GLSL](shaders/47-photoelectric-threshold.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba3/3R7syV8moF7G6bw3KZxke_47-photoelectric-threshold.mp4) |
| [48 · Relativistic light clock](https://gokayfem.github.io/kinetic-atlas/#study-48) | [GLSL](shaders/48-relativistic-light-clock.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba3/sdZYgPiP1cQ8xsCqDSHCu_48-relativistic-light-clock.mp4) |
| [49 · Matter wavelength](https://gokayfem.github.io/kinetic-atlas/#study-49) | [GLSL](shaders/49-matter-wavelength.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba3/_t-RcEQRx4pM58oUWX7hf_49-matter-wavelength.mp4) |
| [50 · Radioactive decay](https://gokayfem.github.io/kinetic-atlas/#study-50) | [GLSL](shaders/50-radioactive-decay.glsl) | [Watch](https://v3b.fal.media/files/b/0ab4eba3/KMjEmqUcxD4GsoUT-6c3P_50-radioactive-decay.mp4) |

## Credits

Built with [glsl-studies](https://github.com/gokayfem/glsl-studies) and [shader-skills](https://github.com/gokayfem/shader-skills). See the [third-party shader notices](licenses/) and [Barlow Condensed font license](assets/fonts/OFL.txt).

## Citation

If you use this repository in your work, please cite it using the BibTeX below or the [citation metadata](CITATION.cff). Please also cite any third-party work you use.

Repository maintained by [Gökay Aydoğan](https://www.researchgate.net/profile/Goekay-Aydogan-2) at [fal.ai](https://fal.ai) ([ORCID](https://orcid.org/0000-0002-2343-9433) · [gokay@fal.ai](mailto:gokay@fal.ai)).

<details>
<summary>📚 <i>BibTeX</i></summary>

```bibtex
@misc{aydogan2026kineticatlas,
  author       = {Gökay Aydoğan},
  title        = {{Kinetic Atlas}},
  year         = {2026},
  howpublished = {\url{https://github.com/gokayfem/kinetic-atlas}},
  note         = {GitHub repository, fal.ai},
  url          = {https://github.com/gokayfem/kinetic-atlas}
}
```

</details>
