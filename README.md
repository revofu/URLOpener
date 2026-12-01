# URLOpener
## 배포 (GitHub Actions)

- `main` 푸시 / PR: `.github/workflows/ci.yml` 이 `flutter analyze` + `flutter test` 실행
- `v*` 태그 푸시: `.github/workflows/release.yml` 이 Linux(.deb, .tar.gz)와 Windows(setup.exe, .zip)를 빌드해 GitHub Release에 자동 업로드

```bash
# pubspec.yaml 의 version 을 올린 뒤
git tag v1.0.1
git push origin v1.0.1
```

Actions 탭에서 `Release` 워크플로를 수동 실행(workflow_dispatch)하면 릴리스 없이 빌드 산출물(Artifacts)만 생성합니다.
