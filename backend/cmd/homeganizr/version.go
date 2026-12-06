package main

import (
	"fmt"

	"github.com/spf13/cobra"
)

func newVersionCmd(version string) *cobra.Command {
	return &cobra.Command{
		Use:   "version",
		Short: "Print the version",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			// The version is the command's output, for a person or a script,
			// not a log line.
			_, err := fmt.Fprintln(cmd.OutOrStdout(), version) //nolint:forbidigo // the version command's output
			return err
		},
	}
}
