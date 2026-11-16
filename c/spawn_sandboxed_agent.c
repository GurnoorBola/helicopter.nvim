/*
 * spawn_sandboxed_agent.c - minimal Landlock sandbox for the agent.
 *
 * This sandbox exists SOLELY to provide a guarantee that the Agent does not
 * accidentally modify files that were not intended to be changed. Although this
 * minimal sandbox may prevent some forms of attacks its goal is NOT to secure
 * an Agent process. For a "true" sandbox, either replace this file with a
 * stronger sandbox implementation or create a small wrapper program around a
 * true sandbox that this program will exec
 */

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/landlock.h>
#include <linux/prctl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

int landlock_create_ruleset(const struct landlock_ruleset_attr *attr,
                            size_t size, uint32_t flags) {
  return syscall(SYS_landlock_create_ruleset, attr, size, flags);
}

int landlock_add_rule(int ruleset_fd, enum landlock_rule_type rule_type,
                      const void *rule_attr, uint32_t flags) {
  return syscall(SYS_landlock_add_rule, ruleset_fd, rule_type, rule_attr,
                 flags);
}

int landlock_restrict_self(int ruleset_fd, uint32_t flags) {
  return syscall(SYS_landlock_restrict_self, ruleset_fd, flags);
}

int add_path_beneath(int ruleset_fd,
                     struct landlock_path_beneath_attr path_beneath,
                     char *path) {
  path_beneath.parent_fd = open(path, O_PATH | O_CLOEXEC);
  if (path_beneath.parent_fd < 0) {
    perror("Agent: failed to sandbox; failed to open directory\n");
    fprintf(stderr, "%s\n", path);
    return 1;
  }

  int err = landlock_add_rule(ruleset_fd, LANDLOCK_RULE_PATH_BENEATH,
                              &path_beneath, 0);
  if (err) {
    perror("Agent: failed to sandbox; failed to add landlock rule\n");
    fprintf(stderr, "%s\n", path);
    return 1;
  }

  close(path_beneath.parent_fd);
  return 0;
}

int add_from_env(char* env_var, int ruleset_fd, struct landlock_path_beneath_attr path_beneath) {
  char *env_writable = getenv(env_var);

  if (env_writable) {
    char *agent_writable = malloc(strlen(env_writable) + 1);
    strcpy(agent_writable, env_writable);

    for (char *path = strtok(agent_writable, ":"); path != NULL;
         path = strtok(NULL, ":")) {
      if (add_path_beneath(ruleset_fd, path_beneath, path)) {
        free(agent_writable);
        return 1;
      }
    }

    free(agent_writable);
  }

  return 0;
}

int setup_landlock() {
  int abi = landlock_create_ruleset(NULL, 0, LANDLOCK_CREATE_RULESET_VERSION);
  if (abi < 0) {
    fprintf(stderr, "Agent: failed to sandbox; landlock not supported\n");
    return 1;
  }

  struct landlock_ruleset_attr ruleset_attr = {
      .handled_access_fs =
          LANDLOCK_ACCESS_FS_WRITE_FILE | LANDLOCK_ACCESS_FS_MAKE_DIR |
          LANDLOCK_ACCESS_FS_MAKE_REG | LANDLOCK_ACCESS_FS_REMOVE_FILE |
          LANDLOCK_ACCESS_FS_REMOVE_DIR};

  int ruleset_fd =
      landlock_create_ruleset(&ruleset_attr, sizeof(ruleset_attr), 0);

  if (ruleset_fd < 0) {
    perror("Agent: failed to sandbox; ruleset creation failed\n");
    return 1;
  }

  // writable directories
  struct landlock_path_beneath_attr writable_beneath_dir = {
      .allowed_access =
          LANDLOCK_ACCESS_FS_WRITE_FILE | LANDLOCK_ACCESS_FS_MAKE_DIR |
          LANDLOCK_ACCESS_FS_MAKE_REG | LANDLOCK_ACCESS_FS_REMOVE_FILE |
          LANDLOCK_ACCESS_FS_REMOVE_DIR};

  writable_beneath_dir.allowed_access &= ruleset_attr.handled_access_fs;

  add_from_env("AGENT_WRITABLE_DIR", ruleset_fd, writable_beneath_dir);

  struct landlock_path_beneath_attr writable_beneath_file = {
      .allowed_access =
          LANDLOCK_ACCESS_FS_WRITE_FILE  };

  writable_beneath_file.allowed_access &= ruleset_attr.handled_access_fs;

  add_from_env("AGENT_WRITABLE_FILE", ruleset_fd, writable_beneath_file);

  if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) {
    perror("Agent: failed to sandbox; failed to set privelages\n");
    close(ruleset_fd);
    return 1;
  }

  if (landlock_restrict_self(ruleset_fd, 0)) {
    perror("Agent: failed to sandbox; failed to enforce ruleset\n");
    close(ruleset_fd);
    return 1;
  }
  close(ruleset_fd);
  return 0;
}

// paths to allow are passed as an environment variable AGENT_WRITABLE
int main(int argc, char *argv[]) {
  if (argc == 1) {
    fprintf(stderr, "Agent: failed to spawn agent; executable unspecified\n");
    return 1;
  }

  char *data_path = getenv("AGENT_DATADIR");

  if (mkdir(data_path, 0770) < 0 && errno != EEXIST) {
    perror("Agent: failed to spawn agent; could not create directory\n");
    return 1;
  }

  setup_landlock();

  execvp(argv[1], argv + 1);
  perror("Agent: failed to spawn agent; error with exec\n");
}
